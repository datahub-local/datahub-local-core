# Spec Delta

## MODIFIED Requirements

### Requirement: LiteLLM authenticates clients and injects upstream credentials

The existing Traefik route `https://data-litellm.<gateway_hostname>` SHALL
remain the only published MCP origin, with no `oauth2-proxy` middleware and no
IngressRoute for any individual MCP Service. `/mcp` SHALL expose every server an
authenticated principal can access, and `/<alias>/mcp` or `/mcp/<alias>` SHALL
expose one server. Every request without a valid LiteLLM session token or
virtual key SHALL receive `401` with a `WWW-Authenticate: Bearer
resource_metadata=...` challenge, and the discovery metadata SHALL name the
LiteLLM origin. OAuth clients SHALL complete protected-resource discovery,
dynamic client registration, S256 PKCE authorization through LiteLLM's Dex SSO,
and token exchange; the signed-in `proxy_admin` owner SHALL see all registered
servers.

All current `mcp_servers` entries SHALL use `auth_type: none` and SHALL set
`allow_all_keys: true`, so the shared read-only LiteLLM virtual key used by
OpenCode and Hermes can call MCP without per-key server grants while every
request still requires a valid LiteLLM virtual key or OAuth session. The
`firecrawl` entry SHALL set `allowed_tools` to `firecrawl_scrape`,
`firecrawl_search` and `firecrawl_map`. No upstream bearer token SHALL be
configured in LiteLLM or forwarded upstream, and LiteLLM SHALL NOT forward the
client's LiteLLM admission credential upstream. LiteLLM SHALL be the sole MCP
entry point for OpenCode and Hermes; neither client SHALL hold an upstream MCP
token or call an MCP Service directly.

#### Scenario: Anonymous MCP access is challenged

- **WHEN** a client sends `POST /mcp` without a credential
- **THEN** LiteLLM answers `401`
- **AND** the `WWW-Authenticate` header points at
  `https://data-litellm.<gateway_hostname>/.well-known/oauth-protected-resource/mcp`

#### Scenario: OAuth login yields a gateway session

- **WHEN** an OAuth-capable client registers, opens the authorization endpoint,
  completes Dex SSO and consent, and exchanges the code
- **THEN** LiteLLM returns a session bearer accepted on `/mcp`
- **AND** `tools/list` shows tools from every server the principal may access

#### Scenario: Upstream credentials stay server-side

- **WHEN** LiteLLM calls the `n8n` MCP server
- **THEN** the request carries no upstream bearer credential
- **AND** the client's LiteLLM key or session token is not sent upstream
- **AND** a header-only client can use a virtual key through
  `x-litellm-api-key` without supplying an n8n credential

### Requirement: NetworkPolicy allows LiteLLM to reach every published server

The OpenDesign ingress NetworkPolicy SHALL admit only the `data` namespace Pod
labeled `app.kubernetes.io/name: litellm` on port 8080; the OpenCode `server`
Pod SHALL NOT reach the sidecar directly. The `opencode-mcp` ingress
NetworkPolicy SHALL admit that same LiteLLM Pod on port 8080 in addition to the
`automation` namespace (for Sympozium personas). The n8n ingress NetworkPolicy
SHALL admit only the `data` namespace LiteLLM Pod on port 8080. Every other
published MCP Service SHALL remain reachable from the LiteLLM Pod on 8080 with
its existing policy. No MCP Service SHALL be given a Traefik IngressRoute, and no
unrelated Pod SHALL gain access to an MCP port.

#### Scenario: LiteLLM reaches the two restricted servers

- **WHEN** the LiteLLM Pod connects to the OpenDesign or opencode-mcp Service
  on 8080
- **THEN** the ingress NetworkPolicy admits the call
- **AND** the MCP handshake succeeds

#### Scenario: Other pods stay blocked

- **WHEN** a Pod outside the allowed selectors connects to OpenDesign, n8n or
  opencode-mcp on 8080
- **THEN** the NetworkPolicy denies it

#### Scenario: MCP Services are not publicly routed

- **WHEN** cluster IngressRoutes are enumerated
- **THEN** no IngressRoute targets an MCP Service
- **AND** the only published MCP origin is the existing `data-litellm` route

## ADDED Requirements

### Requirement: The n8n MCP server is tokenless behind a restricted stdio bridge

The `automation` namespace SHALL run the n8n MCP server as supergateway at the
existing `…-automation-mcp-n8n` Service on port 8080, using the pinned
`supercorp/supergateway` image with
`--stdio "node /n8n-mcp/app/dist/mcp/stdio-wrapper.js"`,
`--outputTransport streamableHttp`, `--stateful`, `--port 8080` and
`--healthEndpoint /healthz`. The container SHALL mount the pinned
`ghcr.io/czlonkowski/n8n-mcp` image as an image volume at `/n8n-mcp`, run as
uid/gid 1000 with a read-only root filesystem and all capabilities dropped, and
keep `NODE_ENV=production`, `WEBHOOK_SECURITY_MODE=permissive`,
`N8N_API_URL`, `N8N_API_KEY` from `n8n-secrets`, `DISABLED_TOOLS` and
`HOME=/tmp`. It SHALL NOT set `AUTH_TOKEN`, `MCP_MODE=http`, `HOST` or `PORT`.
Readiness and liveness SHALL probe `GET /healthz` on 8080, and the memory limit
SHALL be at least 2Gi for per-session stdio children.

An ingress NetworkPolicy on the n8n Pod SHALL admit TCP 8080 only from the
`data` namespace Pod labeled `app.kubernetes.io/name: litellm`. LiteLLM's `n8n`
entry SHALL use `auth_type: none`, and neither LiteLLM, the OpenCode server, nor
Hermes SHALL carry an n8n MCP bearer credential.

#### Scenario: No n8n MCP bearer token exists outside the n8n API key

- **WHEN** the rendered n8n Deployment, LiteLLM Deployment/ConfigMap,
  OpenCode Deployment, and Hermes ConfigMap/Deployment are inspected
- **THEN** none contains `AUTH_TOKEN`, `N8N_MCP_TOKEN`,
  `OPENCODE_N8N_MCP_TOKEN`, or `N8N_MCP_AUTH_TOKEN`
- **AND** the LiteLLM `n8n` entry has `auth_type: none`

#### Scenario: Tokenless stdio bridge serves the n8n tools

- **WHEN** LiteLLM connects to the n8n MCP Service at `/mcp`
- **THEN** supergateway starts `stdio-wrapper.js` and completes the MCP
  handshake
- **AND** the n8n tools are listed and callable through the n8n API

#### Scenario: Only the gateway reaches n8n MCP

- **WHEN** an unrelated Pod connects to the n8n MCP Service on 8080
- **THEN** the ingress NetworkPolicy denies it
- **AND** the LiteLLM Pod is admitted
