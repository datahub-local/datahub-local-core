# Proposal

## Why

`ghcr.io/czlonkowski/n8n-mcp:2.108.0` refuses to start its HTTP mode without a
non-empty `AUTH_TOKEN`. The LiteLLM MCP gateway change therefore put a derived
bearer in LiteLLM's environment (`N8N_MCP_TOKEN`) and kept matching bearers in
OpenCode and Hermes so those clients could call n8n-mcp directly. Other MCP
servers were still reached directly by OpenCode and Hermes as well, leaving two
entry points and duplicated tool/network configuration.

The MCP server's stdio mode needs no token, and LiteLLM already accepts client
MCP traffic with a virtual key. Wrapping n8n-mcp with supergateway and pointing
OpenCode and Hermes at LiteLLM's per-server MCP paths removes the n8n bearer,
makes LiteLLM the single MCP entry point for both clients, and lets the
NetworkPolicies drop direct MCP egress and ingress.

## What Changes

- Replace the n8n-mcp HTTP-mode container with the pinned supergateway image
  running `node /n8n-mcp/app/dist/mcp/stdio-wrapper.js` over Streamable HTTP
  `/mcp` on 8080, with the n8n-mcp image mounted read-only at `/n8n-mcp`.
- Remove `AUTH_TOKEN`, `MCP_MODE=http`, `HOST` and `PORT` from n8n-mcp; keep
  `N8N_API_URL`, the `n8n-secrets` `N8N_API_KEY`, `WEBHOOK_SECURITY_MODE`,
  `DISABLED_TOOLS` and `HOME=/tmp`; expose `/healthz`; raise the memory limit to
  2Gi for per-session stdio children.
- Configure every LiteLLM `mcp_servers` entry with `allow_all_keys: true` so the
  shared read-only virtual key (`litellm-auth-credentials`) can call MCP, keep
  all upstream auth as `auth_type: none`, restrict `firecrawl` to its three
  tools with `allowed_tools`, and remove `N8N_MCP_TOKEN`.
- Point OpenCode's `fc`, `k8s`, `n8n` and `open-design` MCP servers at LiteLLM
  per-server URLs (`/firecrawl/mcp`, `/k8s/mcp`, `/n8n/mcp`,
  `/opendesign/mcp`) with `x-litellm-api-key: Bearer {env:LITELLM_API_KEY}`;
  add the prefixed Firecrawl permission names produced by LiteLLM and remove
  `OPENCODE_N8N_MCP_TOKEN`.
- Point Hermes' ten MCP servers at LiteLLM per-server URLs with
  `x-litellm-api-key: Bearer ${env:OPENAI_API_KEY}`; update the Firecrawl
  include list to LiteLLM's prefixed names and remove `N8N_MCP_AUTH_TOKEN` plus
  the old n8n Authorization header.
- Restrict NetworkPolicies: Hermes and OpenCode server egress keep only
  LiteLLM on 4000 (plus DNS/proxy/dex where already required); OpenDesign MCP
  ingress and n8n MCP ingress admit only the `data` namespace LiteLLM Pod. The
  existing in-cluster agents (Sympozium) keep their direct catalog paths.
- Update the `litellm-mcp-gateway`, `opencode-agent`, `hermes-gateway` and
  `opendesign` specifications.

Not changed: n8n itself, the n8n API key, Sympozium's MCPServer catalog paths,
the LiteLLM route, and the Windows OAuth flow.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `litellm-mcp-gateway`: all entries are tokenless upstream with
  `allow_all_keys: true`; LiteLLM is the sole MCP entry point for OpenCode and
  Hermes; n8n runs tokenless behind supergateway with a LiteLLM-only ingress.
- `opencode-agent`: all MCP servers go through LiteLLM with the gateway key;
  direct MCP egress and the n8n token are removed.
- `hermes-gateway`: all MCP servers go through LiteLLM with the gateway key;
  direct MCP egress and the n8n token are removed.
- `opendesign`: only the LiteLLM Pod reaches its MCP sidecar; OpenCode
  registers it through LiteLLM.

## Impact

- `releases/automation/values/mcp.yaml.gotmpl` — n8n controller, image volume,
  `/tmp`, probes, memory limit and n8n ingress NetworkPolicy.
- `releases/data/values/litellm.yaml.gotmpl` — `allow_all_keys: true`,
  `firecrawl.allowed_tools`; remove `N8N_MCP_TOKEN`.
- `releases/automation/values/opencode.yaml.gotmpl` — LiteLLM MCP URLs/headers,
  prefixed Firecrawl permissions, egress cleanup; remove n8n token.
- `releases/automation/values/hermes.yaml.gotmpl` — LiteLLM MCP URLs/headers,
  Firecrawl include list, remove n8n token/header.
- `releases/automation/values/_kustomize.yaml.gotmpl` — Hermes egress drops
  direct `mcpserver` access.
- `releases/automation/values/opendesign.yaml.gotmpl` — MCP sidecar ingress
  admits only the LiteLLM Pod.
- No new Secret, image pin, Service or Traefik route.
