# Proposal

## Why

LiteLLM `1.110.4` is already deployed at
`https://data-litellm.<gateway_hostname>` and already exposes the MCP gateway
surface: `/.well-known/oauth-protected-resource/mcp` and
`/.well-known/oauth-authorization-server/mcp` answer discovery metadata, and an
unauthenticated `POST /mcp` returns `401` with a `WWW-Authenticate` challenge.
Its keyless OAuth 2.1 DCR flow redirects through LiteLLM's existing Dex SSO. The
release's `proxy_config` has no `mcp_servers` entries, however, so no MCP server
is reachable through it and the servers are only usable from inside the cluster.

A PC outside the cluster cannot use oauth2-proxy for MCP: it only does browser
cookie sessions, while remote MCP clients need OAuth discovery, dynamic client
registration, PKCE, and a bearer session token. Publishing the existing servers
through LiteLLM gives one HTTPS origin, one Dex login, per-client consent, and
upstream credential injection without adding a second gateway.

## What Changes

- Add an `mcp_servers` catalog to the LiteLLM release for every active MCP
  server in the cluster: `k8s`, `github`, `trino`, `firecrawl`, `n8n`,
  `postgres`, `argocd`, `grafana`, `slack`, `opendesign`, `opencode`,
  `homelab_facts`, `semantic`, `semantic_finance`, and `utils`, each pointing at
  its internal Service on port 8080 `/mcp`.
- Keep LiteLLM as the only published MCP origin: no oauth2-proxy on its Traefik
  route and no new IngressRoute for any MCP Service. The aggregate `/mcp` and
  per-server `/<alias>/mcp` paths authenticate with a LiteLLM OAuth session or a
  LiteLLM virtual key.
- Pass the derived n8n bearer to LiteLLM through an environment variable and let
  LiteLLM inject it upstream (`auth_type: bearer_token`); other servers use
  `auth_type: none` because their Services are unauthenticated or mint/own their
  credentials inside the request path. No client admission credential is
  forwarded upstream.
- Admit the `data` namespace LiteLLM Pod on port 8080 in the NetworkPolicies for
  the OpenDesign MCP sidecar and the OpenCode MCP shim, the only two published
  servers whose ingress was restricted away from `data`.
- Document and support Windows-local sign-in: OpenCode v2 registers the remote
  MCP server at `https://data-litellm.<gateway_hostname>/mcp` with OAuth enabled
  by default and completes DCR + PKCE through the browser; other OAuth-capable
  clients use the same discovery flow and header-capable clients use
  `x-litellm-api-key`.
- Exclude duplicates (`mcp-postgres-http` and the `default` namespace Sympozium
  Firecrawl copy) and MCP servers that are not deployed. Adding a new MCP server
  SHALL add its LiteLLM entry in the same change.

## Capabilities

### New Capabilities

- `litellm-mcp-gateway`: the MCP server catalog, LiteLLM client OAuth/SSO and
  virtual-key admission, upstream credential injection, Windows client access,
  and the NetworkPolicy changes needed for LiteLLM to reach every published
  server.

### Modified Capabilities

- `opendesign`: the MCP sidecar's ingress NetworkPolicy admits the `data`
  namespace LiteLLM Pod on 8080 in addition to the OpenCode server Pod.

## Impact

- `releases/data/values/litellm.yaml.gotmpl` — `proxy_config.mcp_servers`
  entries and the `N8N_MCP_TOKEN` environment value.
- `releases/automation/values/opendesign.yaml.gotmpl` — allow the LiteLLM Pod
  on 8080 in the OpenDesign ingress NetworkPolicy.
- `releases/automation/values/opencode.yaml.gotmpl` — allow the LiteLLM Pod on
  8080 in the `opencode-mcp` ingress NetworkPolicy.
- No new Secret, workload, image, database, or Traefik route.
- `datahub-local-ai` MCP servers are referenced by their existing Service names
  and are not modified.
- PostgreSQL, the master key, and the existing `litellm` Dex client are reused.
