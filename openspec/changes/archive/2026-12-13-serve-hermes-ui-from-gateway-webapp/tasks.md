# Tasks

## 1. Values

- [x] 1.1 Add `config.webapp` with `enabled: true`, `host: 0.0.0.0`, `port: 9120` and
  `public_url: https://automation-hermes.<gateway_hostname>`.
- [x] 1.2 Set `dashboard.enabled: false` and remove the chart `dashboard.publicUrl`, `trustedProxies`
  and `auth.provider` wiring.
- [x] 1.3 Move the proxy trust list to `config.dashboard.trusted_proxies` and keep the dex provider
  under `config.dashboard.oauth.self_hosted`.
- [x] 1.4 Replace the legacy Service port with an explicit `webapp` port 9120.
- [x] 1.5 Confirm `bootstrap.overwrite: true` reseeds the existing volume's `config.yaml`; the rendered
  seed init container prints `overwrite=true`, so no one-time re-seed flag is needed.

## 2. Routing and health

- [x] 2.1 Point the IngressRoute backend at the Service's `webapp` port.
- [x] 2.2 Move the NetworkPolicy ingress rule from 9119 to 9120.
- [x] 2.3 Move the readiness curl from 9119 to 9120.

## 3. Verification

- [x] 3.1 `helmfile template` renders the `webapp` port on the Service and container, a 9120 readiness
  curl, a 9120 ingress rule, and no `HERMES_DASHBOARD` environment variable.
- [x] 3.2 The rendered `config.yaml` carries `webapp.enabled`, `webapp.public_url`,
  `dashboard.trusted_proxies` and the dex self-hosted client.
- [ ] 3.3 [UNVERIFIED] Open the origin: the Webapp loads, the deprecation banner is gone, and dex
  OIDC sign-in completes. This Pod cannot reach the cluster.
- [ ] 3.4 [UNVERIFIED] `hermes webapp --status` in the running pod reports the listener on 9120 with
  `self-hosted` among the sign-in providers.
- [x] 3.5 Confirm in the v1.0.1 source that the self-hosted provider reads
  `dashboard.oauth.self_hosted.{issuer,client_id}` and the Webapp listener reads `webapp.public_url`.
- [x] 3.6 Leave the dex staticClient `hermes` untouched: the origin and the `/auth/callback` path are
  unchanged, and that client is configured outside this repository.
