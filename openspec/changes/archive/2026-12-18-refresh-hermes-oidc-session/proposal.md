# Proposal

## Why

Hermes has its own self-hosted Dex OIDC client `hermes`, the same native OIDC pattern Grafana and
Argo CD use, so it does not need oauth2-proxy in front of the Webapp. The provider requested only
`openid profile email`, though, and Dex issues a refresh token only when `offline_access` is in the
scope list. With no refresh token, an expired ID token forced a fresh login round trip, which could
end on `/auth/callback` with HTTP 400 (`Missing PKCE state cookie` or `OAuth state mismatch`), and
Hermes Desktop had nothing to refresh with.

## What Changes

- Keep the Webapp behind its own Dex OIDC client: no `oauth2-proxy-auth` middleware, no
  session-token injection, and the dex egress rule stays.
- Request `openid profile email offline_access` under `config.dashboard.oauth.self_hosted`, matching
  Grafana, so Dex returns a rotating refresh token and Hermes renews the browser and Desktop
  sessions without another callback.

Not changed: the callback URI, the Dex client, the Webapp listener, the Service, the API server or
any other release.

## Capabilities

### Modified Capabilities

- `hermes-gateway`: the Webapp stays its own Dex sign-in gate and requests `offline_access` so an
  expired access token refreshes instead of bouncing through `/auth/callback`.

## Impact

- `releases/automation/values/hermes.yaml.gotmpl`: add `offline_access` to the self-hosted OIDC
  scopes; keep the dex client secret env and the dex egress rule.
- `releases/automation/templates/ingress_route.yaml`: unchanged from the native OIDC route, no
  oauth2-proxy middleware.
- `openspec/specs/hermes-gateway/spec.md`: records the native OIDC gate and the refresh scope.
