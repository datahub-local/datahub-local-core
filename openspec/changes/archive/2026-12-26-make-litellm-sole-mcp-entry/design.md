# Design

## Context

Verified on 2026-12-26 against the running cluster:

- LiteLLM `1.110.4` exposes `/mcp` and per-server `/<alias>/mcp` endpoints and
  accepts `x-litellm-api-key` for virtual keys. The shared client credential
  `litellm-auth-credentials` is the read-only virtual key (`allowed_routes:
  ["llm_api_routes"]`, no `object_permission`); an MCP request with it reached
  the MCP authorization layer and failed only because no server was loaded or
  granted. The OAuth SSO owner is `proxy_admin`.
- `ghcr.io/czlonkowski/n8n-mcp:2.108.0` exits in HTTP mode when `AUTH_TOKEN` is
  absent (`http-server.js` and `http-server-single-session.js`). Its stdio mode
  (`dist/mcp/stdio-wrapper.js`) starts without a token and answered a probe
  `initialize` with the n8n-documentation server and 28 tools.
- `supercorp/supergateway:4.5.0` ships Node `v24.23.0`, satisfying n8n-mcp's
  engine range, and is already the bridge used by postgres and OpenDesign. A
  temporary pod running supergateway over the mounted n8n-mcp image at
  `/n8n-mcp` answered `initialize` and listed 28 tools. n8n-mcp resolves its
  database as `__dirname/../../data/nodes.db`, so `/n8n-mcp/app/dist/mcp/...`
  finds `/n8n-mcp/app/data` without an extra build.
- OpenCode v2 names MCP tools `<server>_<tool>`, where `<tool>` is what the MCP
  server returns. LiteLLM `1.110.4` prefixes every upstream tool with
  `<alias>-<tool>` on its MCP endpoints (the `mcp_remove_single_server_prefix`
  option arrived in a later LiteLLM release). Hermes registers MCP tools as
  `mcp__<server>__<tool>` and applies `tools.include` to the raw upstream name.
  The client configs therefore account for LiteLLM's `<alias>-` prefix instead
  of changing the LiteLLM version.
- OpenCode and Hermes both have the read-only LiteLLM key (`LITELLM_API_KEY` /
  `OPENAI_API_KEY`) from `litellm-auth-credentials` and already have egress to
  LiteLLM on port 4000. Their pods no longer need direct access to MCP pods when
  every server is routed through LiteLLM.

## Goals / Non-Goals

**Goals:**

- LiteLLM is the sole MCP entry point for OpenCode and Hermes (and Windows
  clients); their configs carry only the LiteLLM key.
- No n8n MCP bearer token exists in any workload; n8n-mcp stays tokenless.
- Only the LiteLLM Pod reaches the n8n MCP and OpenDesign MCP sidecar ingress.
- Existing OpenCode/Hermes tool surfaces keep working, including Firecrawl's
  three-tool allowlist.

**Non-Goals:**

- Changing Sympozium's MCPServer catalog (it still calls MCP pods directly).
- Upgrading LiteLLM or changing the model routing.
- Changing n8n, the n8n API key, or the Windows OAuth flow.
- Preserving direct MCP egress for OpenCode or Hermes.

## Decisions

### 1 — n8n-mcp over stdio under supergateway

n8n-mcp's HTTP server cannot start without `AUTH_TOKEN`; running its stdio
wrapper under supergateway removes the token entirely. The n8n controller mounts
the pinned n8n-mcp OCI image read-only at `/n8n-mcp`, runs supergateway as
uid/gid 1000 with a read-only rootfs and a 512Mi `/tmp` emptyDir, exposes
`/healthz` on 8080, and raises the memory limit to 2Gi because each stateful
session spawns a Node child that loads the ~88 MB `nodes.db`.

The n8n ingress NetworkPolicy admits port 8080 only from the `data` namespace
Pod labeled `app.kubernetes.io/name: litellm`.

### 2 — LiteLLM accepts the shared read-only key

Every `mcp_servers` entry sets `allow_all_keys: true`; without it the read-only
virtual key (no `object_permission.mcp_servers`) is refused by the MCP gateway.
Admission still requires a valid LiteLLM virtual key or a completed OAuth/Dex
session; no MCP Service is publicly routed. All entries use `auth_type: none`.
The `firecrawl` entry sets `allowed_tools` to `firecrawl_scrape`,
`firecrawl_search` and `firecrawl_map` so the central gateway keeps the tool
surface every client already expected.

### 3 — OpenCode and Hermes use LiteLLM per-server paths

OpenCode keeps its four server names (`fc`, `k8s`, `n8n`, `open-design`) and
overrides each server in `OPENCODE_CONFIG_CONTENT` to:

- `http://<release>-data-litellm.data.svc.cluster.local:4000/firecrawl/mcp`
- `/k8s/mcp`, `/n8n/mcp`, `/opendesign/mcp`
- `oauth: false`, `headers: {x-litellm-api-key: "Bearer {env:LITELLM_API_KEY}"}`
- the existing startup/catalog/execution timeouts.

`OPENCODE_FIRECRAWL_MCP_URL`, `OPENCODE_K8S_MCP_URL` and
`OPENCODE_N8N_MCP_URL` point at the same LiteLLM URLs for the baked config.
Because LiteLLM prefixes single-server tools with `<alias>-`, OpenCode's action
names for Firecrawl become `fc_firecrawl-firecrawl_scrape`,
`fc_firecrawl-firecrawl_search` and `fc_firecrawl-firecrawl_map`; the
`OPENCODE_CONFIG_CONTENT` permissions allow those three actions. `k8s_*`,
`n8n_*` and `open-design_*` already match the prefixed names through wildcards.
The baked n8n Authorization header expands from an unset env to empty; LiteLLM
prefers `x-litellm-api-key` when both are present.

Hermes maps its ten server keys to the matching LiteLLM per-server paths on
`http://<release>-data-litellm.data.svc.cluster.local:4000/<alias>/mcp`, each
with `headers: {x-litellm-api-key: "Bearer ${env:OPENAI_API_KEY}"}`. Its
Firecrawl `tools.include` names become `firecrawl-firecrawl_scrape`,
`firecrawl-firecrawl_search` and `firecrawl-firecrawl_map`; the other servers
have no include filter. Hermes no longer needs direct `mcpserver` egress.

### 4 — Network boundaries follow the single entry point

- OpenCode server egress removes the direct `mcpserver` 8080 and OpenDesign pod
  8080 rules; it keeps DNS, LiteLLM 4000 and the security egress proxy 3128.
- Hermes egress (the `jsonPatch` in `_kustomize.yaml.gotmpl`) drops the
  `mcpserver` 8080 rule; it keeps DNS, LiteLLM 4000, the security proxy 3128 and
  dex 443.
- OpenDesign ingress on 8080 admits only the `data` namespace LiteLLM Pod.
- `opencode-mcp` ingress keeps the `automation` namespace (Sympozium personas)
  plus the LiteLLM Pod.
- n8n ingress admits only the LiteLLM Pod.

### 5 — Verification

- Render `mcp`, `litellm`, `opencode` and `opendesign` releases; confirm no
  `AUTH_TOKEN`, `N8N_MCP_TOKEN`, `OPENCODE_N8N_MCP_TOKEN` or
  `N8N_MCP_AUTH_TOKEN`, that all LiteLLM entries carry `allow_all_keys: true`,
  and that the rendered NetworkPolicies match.
- After live rollout, verify LiteLLM lists every server and returns tools on
  `/fc`/`/k8s`/`/n8n` paths with the read-only key; verify OpenCode and Hermes
  MCP calls succeed through LiteLLM and direct Pod-to-MCP egress is denied.
