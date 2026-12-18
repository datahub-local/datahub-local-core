# Spec Delta

## MODIFIED Requirements

### Requirement: The only inbound surface is the OIDC-gated gateway Webapp

The release SHALL run the gateway's Webapp (`config.webapp.enabled: true`) on `0.0.0.0:9120` and
expose it through one Traefik `IngressRoute` at `automation-hermes.<gateway_hostname>`, backed by the
Service's named `webapp` port. The deprecated `hermes dashboard` listener SHALL stay off
(`dashboard.enabled: false`), so no `HERMES_DASHBOARD` variable is rendered. The API server SHALL stay
on `127.0.0.1` and the webhook receiver disabled, so the Webapp is the only off-loopback listener.

#### Scenario: The Webapp is the only route

- **WHEN** cluster resources for the release are listed
- **THEN** there is exactly one IngressRoute, pointing at the Service's `webapp` port
- **AND** no listener other than the Webapp binds a non-loopback address
- **AND** the Deployment renders no `HERMES_DASHBOARD` environment variable

#### Scenario: The Webapp is its own sign-in gate

- **WHEN** the Hermes IngressRoute is rendered
- **THEN** the Host route forwards directly to the Webapp Service with no oauth2-proxy middleware
- **AND** no `/oauth2/` route exists

#### Scenario: Nothing else reaches the pod

- **WHEN** a connection to port 9120 arrives from an address outside Traefik's node network and the
  pod CIDR
- **THEN** the NetworkPolicy denies it

#### Scenario: Every Traefik replica can reach the Webapp

- **WHEN** Traefik on a node other than the one hosting the Pod forwards a request to port 9120
- **THEN** the request is admitted, because a gVisor sandbox sees such a peer SNATed to the pod
  network's gateway address rather than the node address

### Requirement: The Webapp signs in through dex at its own public URL

The Webapp SHALL authenticate against dex through `config.dashboard.oauth.self_hosted` (client
`hermes`) with scopes `openid profile email offline_access`, because upstream fails closed without
a provider on a non-loopback bind and dex issues a refresh token only when `offline_access` is
requested. It SHALL set `config.webapp.public_url` and `config.dashboard.trusted_proxies` so the
callback origin matches the registered redirect URI and session cookies are `Secure`. It SHALL NOT
read `dashboard.public_url`, which is the deprecated dashboard's origin.

#### Scenario: Sign-in goes through dex

- **WHEN** the Webapp origin is opened without a session
- **THEN** it redirects to the sign-in page and the callback returns through dex
- **AND** `/api/status` reports `auth_required: true` with `self-hosted` among `auth_providers`

#### Scenario: An expired access token refreshes without a callback

- **WHEN** the ID token expires while its refresh token is still valid
- **THEN** the Webapp or Hermes Desktop exchanges the refresh token at dex and continues
- **AND** the browser does not return through `/auth/callback`, so a stale PKCE state cannot answer
  HTTP 400
