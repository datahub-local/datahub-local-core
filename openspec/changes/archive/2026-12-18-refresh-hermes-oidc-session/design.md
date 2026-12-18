# Design

## Context

Grafana authenticates against the same `security-dex` instance with native `generic_oauth` and
requests `scopes: "openid email profile groups offline_access"`. Dex 2.46 issues a refresh token
only when the connector supports refresh and `offline_access` was requested
(`server/grants/authcode.go`). Hermes v1.0.1's bundled `plugins/dashboard_auth/self_hosted` provider
defaults to `openid profile email`, so Dex returns no refresh token even though the provider
supports `refresh_session`.

With no refresh token, the Webapp session ends when the Dex ID token expires. The middleware then
sends the browser to `/login`, which starts an OIDC round trip through `/auth/callback`; when the
PKCE state cookie is missing or stale, that route answers HTTP 400. Hermes Desktop gets the same
issue: its native sign-in hands it a refresh token only when Dex issued one, and otherwise it must
run a new browser sign-in when the access token expires.

## Decisions

### 1 — Hermes keeps its own OIDC gate

The IngressRoute forwards directly to the Webapp with no `oauth2-proxy-auth` middleware and no
`/oauth2/` route. The gateway keeps `config.dashboard.oauth.self_hosted`, the shared Dex client
secret in `HERMES_DASHBOARD_OIDC_CLIENT_SECRET`, and the `192.168.31.0/24:443` dex egress rule. This
matches Grafana and Argo CD, which authenticate with their own Dex clients rather than oauth2-proxy.

### 2 — Request `offline_access` for refresh tokens

`config.dashboard.oauth.self_hosted.scopes` is `openid profile email offline_access`. Dex then
returns a refresh token on the authorization-code exchange. In the browser, the Webapp's cookie
gate refreshes the expired ID token with the `hermes_session_rt_<gateway>` cookie and rotates the
cookies on the response; Hermes Desktop keeps the refresh token in its native token set and calls
`/auth/native/refresh`. Normal session expiry no longer reaches `/auth/callback`, so it cannot hit
the stale-PKCE 400 path.

## Risks

- Dex only issues a refresh token when its configured connector implements `RefreshConnector`.
  Grafana already requests `offline_access` against the same Dex deployment; if that Dex
  connector does not support refresh, the scope change is a no-op rather than a regression.
- A genuinely abandoned login that returns to `/auth/callback` after the upstream 10-minute PKCE
  cookie TTL still answers 400; the upstream fix is open as NousResearch/hermes-agent#126089. This
  change removes the normal expiry path into it without patching the image.
