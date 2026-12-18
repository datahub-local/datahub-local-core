# Tasks

## 1. Native OIDC

- [x] 1.1 Keep the Hermes IngressRoute forwarding directly to the Service's `webapp` port, with no
  `oauth2-proxy-auth` middleware and no `/oauth2/` route.
- [x] 1.2 Keep `config.dashboard.oauth.self_hosted` with the Dex client `hermes` and
  `HERMES_DASHBOARD_OIDC_CLIENT_SECRET`, and keep the dex egress rule.

## 2. Refresh scope

- [x] 2.1 Set `config.dashboard.oauth.self_hosted.scopes` to `openid profile email offline_access`.
- [x] 2.2 Confirm in the v1.0.1 source that the self-hosted provider reads `scopes` and sends the
  refresh grant to Dex, and that the cookie gate and `/auth/native/refresh` rotate the session.

## 3. Specification and verification

- [x] 3.1 Record the native gate and the refresh scope under `hermes-gateway`.
- [x] 3.2 `helmfile template` in `releases/automation` renders the scopes in `config.yaml`, no
  oauth2-proxy middleware on the Hermes route, and the dex egress rule.
- [x] 3.3 `openspec validate --all` passes.
- [ ] 3.4 [UNVERIFIED] After the Hermes session expires, the Webapp reloads through the refresh
  token and Hermes Desktop reconnects without HTTP 400 or a login loop. This Pod cannot reach the
  cluster or run the desktop app.
