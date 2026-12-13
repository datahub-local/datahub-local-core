# Design

## Context

The release runs `nousresearch/hermes-agent:v1.0.1` with the chart's default `gateway run` argument.
The chart (1.33.0) has no `webapp` block: it renders `.Values.config` into `config.yaml` and only
special-cases `dashboard.enabled` to start the deprecated `hermes dashboard` s6 service, set
`HERMES_DASHBOARD=1`, derive `dashboard.public_url`/`dashboard.trusted_proxies` and add a TCP
readiness probe on the legacy Service port.

Upstream's `gateway/webapp_listener.py` reads `webapp.enabled`, `webapp.host`, `webapp.port` and
`webapp.public_url` from the gateway home's `config.yaml` and binds that address on the gateway's own
listener. A non-loopback bind or non-loopback `public_url` engages the dashboard sign-in gate, which
reads `dashboard.oauth.self_hosted` and `dashboard.trusted_proxies`. The callback is
`<webapp.public_url>/auth/callback`, the same path the dex client already registers.

## Decisions

### 1 — Enable the Webapp through `config`, not a second workload

`config.webapp` is the upstream switch for the gateway's listener. The chart passes the block through
unchanged, and the gateway already runs, so no extra container, Service or command is needed. The
`hermes webapp` CLI is the launcher and sign-in management tool, not a server process to supervise.

### 2 — `dashboard.enabled: false`, but keep the `config.dashboard` sign-in block

The chart's dashboard switch controls only the deprecated listener and its derived config, so it goes
off. The sign-in gate is not the dashboard: upstream's self-hosted OIDC plugin activates from
`config.dashboard.oauth.self_hosted` and the Webapp listener reads `config.dashboard.trusted_proxies`.
Both stay, and the external origin moves to `config.webapp.public_url`, because the Webapp never reads
`dashboard.public_url`.

The release already sets `bootstrap.overwrite: true`, so the seed init container replaces the existing
volume's `config.yaml` on the next start. A one-time re-seed flag is not needed for this upgrade.

### 3 — 9120 with a named `webapp` port

Upstream's default Webapp port is 9120. The chart's `service.ports` is the only way to replace the
legacy dashboard port and it also renders the matching `containerPort`, so the Service, the Ingress
backend and the container all name the same `webapp` port. The NetworkPolicy ingress rule and the
readiness curl move with it; leaving either on 9119 would advertise a port nothing listens on.

### 4 — The dex client does not change

The registered callback is `https://automation-hermes.<gateway_hostname>/auth/callback`, and the
Webapp uses the same path and origin. The shared client secret still reaches the pod as
`HERMES_DASHBOARD_OIDC_CLIENT_SECRET`; upstream's env name is historical and applies to both listeners.

## Risks

- The Webapp renderer must ship in the image. If `dist-webapp` is absent it would be built at first
  start; with a read-only rootfs that build path is not writable. The image is the upstream release the
  chart targets and its docs treat the Webapp as shipped, but this container cannot inspect the image.
- The first boot, the Webapp listener fails closed if the OIDC block is malformed; readiness then keeps
  the pod out of the Service, which is the intended failure mode.
