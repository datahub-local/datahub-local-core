# Design

## Context

Verified against the running cluster and the deployed `litellm:1.110.4` pod on
2026-12-26:

- LiteLLM is deployed as `datahub-local-core-data-litellm` in `data`, behind
  the existing Traefik route `https://data-litellm.<gateway_hostname>` with no
  oauth2-proxy middleware. Its `PROXY_BASE_URL` is that public HTTPS origin.
- `GET /.well-known/oauth-protected-resource/mcp` returns
  `{"authorization_servers":["https://data-litellm.<gateway_hostname>/mcp"],...}`.
- `GET /.well-known/oauth-authorization-server/mcp` returns the gateway as the
  issuer with `/register`, `/authorize/mcp-session`, `/token` and
  `/introspect`.
- `POST /mcp` without a credential returns `401` with
  `WWW-Authenticate: Bearer resource_metadata="https://data-litellm.<gateway_hostname>/.well-known/oauth-protected-resource/mcp"`.
- The installed code contains `litellm/proxy/mcp_server/gateway_dcr_flow.py` and
  `discoverable_endpoints.py`, implementing stateless RFC 7591 registration,
  S256 PKCE, an authorize redirect through LiteLLM SSO, a `/ui/connect` consent
  page, and minted session tokens. LiteLLM already has `GENERIC_CLIENT_ID=litellm`,
  the Dex endpoints, and `default_internal_user_params.user_role=proxy_admin`.
- `MCPServerConfig` accepts `url`, `transport`, `auth_type`, `auth_value`,
  `timeout`, `allow_all_keys` and `available_on_public_internet`; the last two
  default to `false` and `true` respectively. The default `true` only affects
  IP filtering, not authentication.
- Probing the MCP Services from the LiteLLM pod with an MCP `initialize` request:
  `k8s`, `github`, `trino`, `firecrawl`, `postgres`, `argocd`, `grafana`,
  `slack`, `homelab-facts`, `semantic`, `semantic-finance` and `utils` answer
  `200`; `n8n` answers `401` without its derived bearer; `opencode-mcp` and
  `opendesign` refuse the connection because their ingress NetworkPolicies do
  not admit the `data` namespace; the `default` namespace Sympozium Firecrawl
  copy answers `403` to the FQDN Host.
- OpenCode v2 remote MCP servers use OAuth by default. Its client uses DCR when
  CIMD is unavailable and registers loopback HTTP redirect URIs of the form
  `http://127.0.0.1:<port>/mcp/oauth/callback` or `/callback`; LiteLLM's
  `register_aggregate_client` accepts HTTPS or loopback HTTP redirect URIs and
  requires S256 PKCE. Tokens are stored locally outside project config.
- The OpenCode MCP shim admits only the `automation` namespace on 8080, and the
  OpenDesign MCP sidecar admits only the OpenCode `server` Pod on 8080.

## Goals / Non-Goals

**Goals:**

- One published MCP origin, `https://data-litellm.<gateway_hostname>`, exposing
  every active cluster MCP server through LiteLLM.
- OAuth login from a Windows PC outside the cluster, including OpenCode v2,
  handled by LiteLLM's existing discovery/DCR flow and Dex SSO.
- Upstream credentials injected by LiteLLM; no upstream secret in a client
  config or returned to a client.
- Least-privilege NetworkPolicies, with only the LiteLLM Pod added to the two
  restricted MCP servers.

**Non-Goals:**

- Deploying any new MCP server.
- Changing model routing, provider keys, the LiteLLM admin UI, or the model API.
- Changing existing internal agent registrations (Hermes, Sympozium, OpenCode)
  from direct Service URLs to LiteLLM.
- Publishing the `mcp-postgres-http` stale duplicate or the Sympozium-owned
  Firecrawl duplicate in `default`.
- Replacing oauth2-proxy for browser UIs; it stays out of the MCP path.

## Decisions

### 1 — LiteLLM is the MCP gateway and authorization server

Use the MCP gateway already present in LiteLLM `1.110.4` instead of adding
`mcp-oauth-gateway`, `MCPBouncer`, or Traefik Hub. LiteLLM already owns the
`data-litellm` hostname and Dex client, already enforces API keys, and already
serves the OAuth protected-resource and authorization-server metadata. Its
keyless aggregate DCR flow gives OAuth-only clients a browser sign-in through
the existing Dex SSO without a second container or Traefik plugin.

### 2 — The server catalog and its aliases

Add the following entries under `proxy_config.mcp_servers` in
`releases/data/values/litellm.yaml.gotmpl`:

| Alias | Internal URL | `auth_type` | Timeout |
| --- | --- | --- | --- |
| `k8s` | `http://<release>-automation-mcp-k8s.automation.svc.cluster.local:8080/mcp` | `none` | 60 |
| `github` | `http://<release>-automation-mcp-github.automation.svc.cluster.local:8080/mcp` | `none` | 60 |
| `trino` | `http://<release>-automation-mcp-trino.automation.svc.cluster.local:8080/mcp` | `none` | 120 |
| `firecrawl` | `http://<release>-automation-mcp-firecrawl-http.automation.svc.cluster.local:8080/mcp` | `none` | 300 |
| `n8n` | `http://<release>-automation-mcp-n8n.automation.svc.cluster.local:8080/mcp` | `bearer_token` | 60 |
| `postgres` | `http://<release>-automation-mcp-postgres.automation.svc.cluster.local:8080/mcp` | `none` | 120 |
| `argocd` | `http://<release>-automation-mcp-argocd.automation.svc.cluster.local:8080/mcp` | `none` | 60 |
| `grafana` | `http://<release>-automation-mcp-grafana.automation.svc.cluster.local:8080/mcp` | `none` | 60 |
| `slack` | `http://<release>-automation-mcp-slack.automation.svc.cluster.local:8080/mcp` | `none` | 60 |
| `opendesign` | `http://<release>-automation-opendesign.automation.svc.cluster.local:8080/mcp` | `none` | 300 |
| `opencode` | `http://<release>-automation-opencode-mcp.automation.svc.cluster.local:8080/mcp` | `none` | 900 |
| `homelab_facts` | `http://datahub-local-ai-mcp-homelab-facts.automation.svc.cluster.local:8080/mcp` | `none` | 60 |
| `semantic` | `http://datahub-local-ai-mcp-semantic.automation.svc.cluster.local:8080/mcp` | `none` | 60 |
| `semantic_finance` | `http://datahub-local-ai-mcp-semantic-finance.automation.svc.cluster.local:8080/mcp` | `none` | 60 |
| `utils` | `http://datahub-local-ai-mcp-utils.automation.svc.cluster.local:8080/mcp` | `none` | 60 |

The timeout covers the longest tool call: `opencode`'s `run_task` can wait up to
300 seconds and its Hermes client allows 900, and Firecrawl/OpenDesign can run
long, so those entries get the higher caps rather than the default.

Excluded: `datahub-local-core-automation-mcp-postgres-http` (stale duplicate of
`postgres`) and `datahub-local-core-automation-sympozium-mcp-firecrawl-http` in
`default` (Sympozium's own Firecrawl copy; `firecrawl` is the shared HTTP
instance). A future MCP server is only published by adding its entry in the
change that deploys it.

### 3 — Upstream authentication stays inside LiteLLM

`n8n` refuses requests without the derived bearer. Set
`N8N_MCP_TOKEN` in LiteLLM's environment to
`sha256(security_github_client_secret) | trunc 32`, the same derivation used by
OpenCode and Hermes, and point the server's `auth_value` at
`os.environ/N8N_MCP_TOKEN` so the rendered ConfigMap does not contain the token.
The other servers take `auth_type: none`: the GitHub MCP proxy mints its own
manager token per request, the other catalog servers are authenticated only at
the cluster boundary, and the `datahub-local-ai` servers and OpenDesign/OpenCode
sidecars have no client auth.

LiteLLM must not forward the client's LiteLLM admission header upstream. The
LiteLLM key stays in `x-litellm-api-key` (or the gateway OAuth session token),
while LiteLLM sends only the configured upstream credential. The signed-in
`proxy_admin` user sees all configured servers; non-admin virtual keys need
explicit MCP server grants (the default `allow_all_keys: false` is kept).

### 4 — Windows local clients use OAuth, with API-key fallback

A Windows PC reaches the existing `data-litellm` HTTPS origin over the LAN or
the existing Tailscale route; the wildcard `*.homelab.alvsanand.com`
certificate is already trusted. No new port or Traefik route is introduced and
no oauth2-proxy middleware is placed on this path.

For OpenCode v2 on Windows, the local config is:

```json
{
  "mcp": {
    "servers": {
      "litellm": {
        "type": "remote",
        "url": "https://data-litellm.<gateway_hostname>/mcp"
      }
    }
  }
}
```

or `opencode mcp add litellm --url https://data-litellm.<gateway_hostname>/mcp`.
OAuth defaults to on. `opencode mcp auth litellm` (or `/mcps` in the TUI) opens
the browser, LiteLLM redirects through Dex SSO, the consent/connect page in
LiteLLM selects the servers, and OpenCode exchanges the code at
`http://127.0.0.1:<port>/mcp/oauth/callback` or `/callback`. Tokens are stored in
OpenCode's local auth store, not in `opencode.json`. OpenCode can also point at
one server with `https://data-litellm.<gateway_hostname>/<alias>/mcp`.

A client that supports custom headers can bypass the browser flow with
`oauth: false` and `x-litellm-api-key: Bearer <virtual key>` (or
`Authorization: Bearer <virtual key>`). No upstream token is needed in either
mode: the client only authenticates to LiteLLM.

### 5 — NetworkPolicy admits only LiteLLM from `data`

The `data` namespace LiteLLM Pod carries `app.kubernetes.io/name: litellm`.
Add a `namespaceSelector` for `kubernetes.io/metadata.name: data` plus that pod
selector on port 8080 to:
- `releases/automation/values/opendesign.yaml.gotmpl` — the OpenDesign MCP
  sidecar ingress policy, alongside the existing OpenCode `server` pod selector;
- `releases/automation/values/opencode.yaml.gotmpl` — the `mcp-ingress` policy,
  alongside the existing `automation` namespace selector.

No other MCP server has an ingress NetworkPolicy blocking `data`; the catalog
and `datahub-local-ai` Services are already reachable from the LiteLLM Pod. No
new egress policy is added to LiteLLM, because its model-provider and database
egress already exists.

### 6 — Verification on the live cluster

After ArgoCD applies the change:
1. `GET /v1/mcp/server` with the master key lists all 15 servers.
2. `POST /mcp` without a credential returns `401` and the discovery metadata
   names `https://data-litellm.<gateway_hostname>/mcp`.
3. From a Windows shell, `opencode mcp auth` completes Dex login and
   `opencode mcp list` shows the server connected with tools from more than one
   server; a tool call to n8n proves the upstream bearer is injected.
4. The LiteLLM pod can connect to `opendesign` and `opencode` on 8080 after the
   NetworkPolicy changes, and untrusted Pods still cannot.

## Trade-offs and alternatives

- **oauth2-proxy on the MCP route**: rejected. It only issues browser cookie
  sessions and cannot satisfy MCP OAuth discovery/DCR or loopback callbacks.
- **A separate mcp-oauth-gateway container**: rejected because LiteLLM already
  implements the same OAuth surface and owns the Dex client; a second gateway
  would duplicate auth and credentials.
- **Direct Traefik routes with Basic auth**: rejected for remote MCP clients
  because it has no SSO, no per-client consent, and no per-server OAuth token.
- **Tailscale-only MCP access**: useful as network transport, but not a login
  story; this change keeps the existing LiteLLM HTTPS origin and works over
  either LAN or Tailscale.
- **Publishing through LiteLLM makes the owner's tool surface reachable to any
  valid LiteLLM session/key.** A non-admin key can be restricted per server;
  the SSO owner already has proxy_admin. MCP admission still requires either a
  valid LiteLLM key or a completed Dex OAuth flow.
