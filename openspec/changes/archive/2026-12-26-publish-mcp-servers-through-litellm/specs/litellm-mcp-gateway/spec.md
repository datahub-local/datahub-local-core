# Spec Delta

## ADDED Requirements

### Requirement: Every active MCP server is registered in LiteLLM

The `data` LiteLLM release SHALL declare one entry under top-level `mcp_servers`
in its rendered `config.yaml` for every active MCP server in the cluster:
`k8s`, `github`, `trino`, `firecrawl`, `n8n`, `postgres`, `argocd`, `grafana`,
`slack`, `opendesign`, `opencode`, `homelab_facts`, `semantic`,
`semantic_finance`, and `utils`. Each entry SHALL point at the server's internal
Service on port 8080 `/mcp` with `transport: http`, an explicit `auth_type`, and
a timeout long enough for its longest tool call (300 seconds for Firecrawl and
OpenDesign, 900 seconds for OpenCode, 120 seconds for Trino and PostgreSQL, 60
seconds for the rest). The release SHALL NOT register the stale
`datahub-local-core-automation-mcp-postgres-http` duplicate, the Sympozium
Firecrawl copy in `default`, or an MCP server that is not deployed in the
cluster; adding a new MCP server SHALL add its entry in the same change that
deploys it.

#### Scenario: The full catalog is present

- **WHEN** the rendered LiteLLM ConfigMap is read
- **THEN** `mcp_servers` has the 15 aliases listed above
- **AND** every entry has `transport: http` and a `/mcp` URL on port 8080

#### Scenario: Duplicates and undeployed servers are absent

- **WHEN** `mcp_servers` is inspected
- **THEN** no `postgres_http` or Sympozium Firecrawl entry exists
- **AND** no Service name is used twice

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

LiteLLM SHALL apply each server's configured upstream authentication: the `n8n`
entry SHALL use `auth_type: bearer_token` with `auth_value` read from the
environment variable `N8N_MCP_TOKEN`, derived from
`.StateValues.security_github_client_secret | sha256sum | trunc 32`, so the
rendered ConfigMap contains no token; the other entries SHALL use
`auth_type: none`. LiteLLM SHALL NOT forward the client's LiteLLM admission
credential upstream. Non-admin virtual keys SHALL reach only the MCP servers
explicitly granted to them; the default `allow_all_keys: false` SHALL remain.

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
- **THEN** the request carries the derived `Authorization: Bearer` from
  `N8N_MCP_TOKEN`
- **AND** the client's LiteLLM key or session token is not sent upstream
- **AND** a header-only client can use a virtual key through
  `x-litellm-api-key` without supplying the n8n credential

### Requirement: Windows-local MCP clients can sign in from outside the cluster

A Windows PC SHALL be able to use the published MCP origin over HTTPS on the LAN
or the existing Tailscale route with the `*.homelab.alvsanand.com` certificate
trusted. LiteLLM's DCR registration SHALL accept the loopback HTTP redirect URI
an OAuth client registers on Windows and SHALL require S256 PKCE. OpenCode v2 on
Windows SHALL configure a remote MCP server with `type: remote`,
`url: https://data-litellm.<gateway_hostname>/mcp` (or a per-server
`/<alias>/mcp` path), with OAuth enabled by default; `opencode mcp auth` or
`/mcps` SHALL open the browser, complete Dex sign-in and LiteLLM consent, and
store the resulting tokens outside the project configuration. A generic
OAuth-capable MCP client SHALL use the same discovery flow, and a
header-capable client SHALL be able to authenticate with
`oauth: false` and `x-litellm-api-key: Bearer <virtual key>`.

#### Scenario: OpenCode signs in locally on Windows

- **WHEN** OpenCode on Windows connects to the LiteLLM MCP URL and the user
  starts authentication
- **THEN** the browser completes the LiteLLM → Dex flow and returns to
  OpenCode's loopback callback
- **AND** `opencode mcp list` reports the server connected with tools from more
  than one registered server
- **AND** the tokens are stored in OpenCode's local auth store, not
  `opencode.json`

#### Scenario: A second OAuth client works in the same way

- **WHEN** another OAuth-capable MCP client uses the same URL on Windows
- **THEN** it discovers the LiteLLM authorization server and completes the
  same PKCE login

#### Scenario: An API-key client skips browser login

- **WHEN** a client sets `oauth: false` and sends a LiteLLM virtual key in
  `x-litellm-api-key`
- **THEN** LiteLLM admits the request without a browser flow
- **AND** only that key's granted servers are visible

### Requirement: NetworkPolicy allows LiteLLM to reach every published server

The OpenDesign ingress NetworkPolicy SHALL admit the `data` namespace Pod
labeled `app.kubernetes.io/name: litellm` on port 8080 in addition to the OpenCode
`server` Pod. The `opencode-mcp` ingress NetworkPolicy SHALL admit that same
LiteLLM Pod on port 8080 in addition to the `automation` namespace. Every other
published MCP Service SHALL remain reachable from the LiteLLM Pod on 8080 with
its existing policy. No MCP Service SHALL be given a Traefik IngressRoute, and no
unrelated Pod SHALL gain access to an MCP port.

#### Scenario: LiteLLM reaches the two restricted servers

- **WHEN** the LiteLLM Pod connects to the OpenDesign or opencode-mcp Service
  on 8080
- **THEN** the ingress NetworkPolicy admits the call
- **AND** the MCP handshake succeeds

#### Scenario: Other pods stay blocked

- **WHEN** a Pod outside the allowed selectors connects to OpenDesign or
  opencode-mcp on 8080
- **THEN** the NetworkPolicy denies it

#### Scenario: MCP Services are not publicly routed

- **WHEN** cluster IngressRoutes are enumerated
- **THEN** no IngressRoute targets an MCP Service
- **AND** the only published MCP origin is the existing `data-litellm` route
