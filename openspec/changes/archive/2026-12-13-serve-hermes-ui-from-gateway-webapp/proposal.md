# Proposal

## Why

The standalone `hermes dashboard` is deprecated: the image now shows "The Web Dashboard is
deprecated: the gateway's Webapp (`hermes webapp`) and Hermes Desktop replace it." The release still
runs that dashboard: `dashboard.enabled: true`, the Service and Ingress use its port 9119, and the
readiness probe curls it.

The replacement is the gateway's own Webapp listener. The gateway already runs; `webapp.enabled`
makes it bind `0.0.0.0:9120` and serve the browser workspace, behind the same dex OIDC gate the
dashboard used.

## What Changes

- Turn on `config.webapp` (`enabled`, `host: 0.0.0.0`, `port: 9120`, `public_url`) and set
  `dashboard.enabled: false`, so the gateway serves the Webapp and the deprecated dashboard s6
  service never starts.
- Move the external origin to `webapp.public_url` and the proxy trust list to
  `config.dashboard.trusted_proxies`, because the Webapp reads those keys and ignores
  `dashboard.public_url`; the chart only writes them under `dashboard` while `dashboard.enabled` is
  true.
- Keep the dex sign-in configuration under `config.dashboard.oauth.self_hosted`: upstream reuses the
  dashboard auth plugin and the same `/auth/callback` path for the Webapp.
- Replace the legacy Service port with an explicit named `webapp` port 9120, point the IngressRoute
  at it, move the NetworkPolicy ingress rule and the readiness curl to 9120.

Not changed: the dex client and its callback URI, the app's Slack, MCP, model, plugin, backup,
security or scheduling configuration, and every other release.

## Capabilities

### Modified Capabilities

- `hermes-gateway`: the inbound surface, its port and its readiness check become the gateway Webapp,
  and the dex callback is named for it.

## Impact

- `releases/automation/values/hermes.yaml.gotmpl`: `config.webapp`, `config.dashboard` and the Service,
  NetworkPolicy and probe ports.
- `releases/automation/templates/ingress_route.yaml`: the backend port name.
- `openspec/specs/hermes-gateway/spec.md`: updated by the delta on archive.
