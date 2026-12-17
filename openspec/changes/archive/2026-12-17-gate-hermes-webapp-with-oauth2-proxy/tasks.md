# Tasks

## 1. Routing

- [x] 1.1 Add `security/oauth2-proxy-auth` to the `automation-hermes` Host route and route
  `/oauth2/` to the oauth2-proxy Service in `security`.
- [x] 1.2 Add a Traefik headers middleware injecting `X-Hermes-Session-Token` on the gated route.
- [x] 1.3 Add the higher-priority Desktop route for `X-Hermes-Session-Token` and `/api/` `?token=`
  requests, which Hermes verifies itself.

## 2. Hermes values

- [x] 2.1 Remove `dashboard.oauth.self_hosted` and `HERMES_DASHBOARD_OIDC_CLIENT_SECRET`.
- [x] 2.2 Set `HERMES_DASHBOARD_SESSION_TOKEN` from the same derived shared secret as the
  Traefik middleware.
- [x] 2.3 Remove the dex egress rule and its comments from `_kustomize.yaml.gotmpl`.

## 3. Specification and verification

- [x] 3.1 Record the auth and egress delta under `hermes-gateway`.
- [x] 3.2 `helmfile template` in `releases/automation` renders the oauth2-proxy routes,
  middleware, session-token env and no dex egress rule.
- [x] 3.3 `openspec validate --all` passes.
- [ ] 3.4 [UNVERIFIED] Open the origin anonymously, finish oauth2-proxy sign-in, let the
  oauth2-proxy session expire, sign in again and confirm the Webapp loads without HTTP 400 or a
  login loop. This Pod cannot reach the cluster.
- [ ] 3.5 [UNVERIFIED] Hermes Desktop connects with the derived session token in Session token
  mode. This Pod cannot run the desktop app.
