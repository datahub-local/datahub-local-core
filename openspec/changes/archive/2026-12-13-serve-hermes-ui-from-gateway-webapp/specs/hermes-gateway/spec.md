# Spec Delta

## REMOVED Requirements

### Requirement: The only inbound surface is the OIDC-gated dashboard

**Reason**: The standalone dashboard is deprecated and its listener is turned off; keeping the
requirement would describe a port nothing binds.

**Migration**: Use "The only inbound surface is the OIDC-gated gateway Webapp" below. The origin and
the dex client are unchanged.

### Requirement: The dex client names the dashboard callback

**Reason**: The callback now belongs to the Webapp listener, not the dashboard.

**Migration**: Use "The dex client names the Webapp callback" below. The registered URI is unchanged.

## ADDED Requirements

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
`hermes`), because upstream fails closed without a provider on a non-loopback bind. It SHALL set
`config.webapp.public_url` and `config.dashboard.trusted_proxies` so the callback origin matches the
registered redirect URI and session cookies are `Secure`. It SHALL NOT read `dashboard.public_url`,
which is the deprecated dashboard's origin.

#### Scenario: Sign-in goes through dex

- **WHEN** the Webapp origin is opened without a session
- **THEN** it redirects to the sign-in page and the callback returns through dex
- **AND** `/api/status` reports `auth_required: true` with `self-hosted` among `auth_providers`

### Requirement: The dex client names the Webapp callback

The dex staticClient `hermes` SHALL list exactly the Webapp callback
`https://automation-hermes.<gateway_hostname>/auth/callback` and SHALL reuse the shared client
secret already used by the other dex clients. The gateway SHALL read that secret from
`HERMES_DASHBOARD_OIDC_CLIENT_SECRET`, never from `config.yaml`, which renders into a ConfigMap.

#### Scenario: The callback is registered

- **WHEN** dex is asked to complete a login started from the Webapp origin
- **THEN** the callback URI matches the registered entry and the login completes
- **AND** the client secret reaches the Pod only as an environment variable

## MODIFIED Requirements

### Requirement: Egress is DNS, LiteLLM, MCP, the egress proxy, and dex

The chart's NetworkPolicy SHALL stay enabled and its `/spec/egress` list SHALL be replaced by a
`jsonPatch` in `releases/automation/values/_kustomize.yaml.gotmpl`, because the chart template always
emits either `0.0.0.0/0` except RFC1918 or an allow-all and has no "no internet" switch; a strategic
merge would keep the public rule, so the patch replaces the list.

Egress SHALL allow DNS to `kube-system`'s kube-dns, the `app.kubernetes.io/name: mcpserver` pods on
8080, LiteLLM on 4000, the `security` egress proxy on 3128, and `192.168.31.0/24` on 443. That last
rule is dex: the Webapp's OIDC issuer is published through Traefik, which runs hostNetwork, so the
issuer hostname resolves to an RFC1918 node address that no Service selector can match. No rule SHALL
allow a general public address. Ingress SHALL stay limited to the Webapp listener on 9120 from
Traefik's node network and the pod CIDR.

The gateway SHALL set `HTTP_PROXY` and `HTTPS_PROXY` to the proxy Service and `NO_PROXY` to the
cluster and gateway-host suffix, so LiteLLM, the MCP pods, the API server and dex bypass the proxy
while Slack, GitHub and PyPI go through it.

#### Scenario: There is no direct path to the internet

- **WHEN** the gateway or a tool in it opens a socket to a public address without the proxy
- **THEN** the NetworkPolicy denies it
- **AND** the same request through `HTTPS_PROXY` succeeds only when the proxy's allowlist matches

#### Scenario: The Kubernetes API is unreachable from the agent

- **WHEN** the gateway tries to reach the API server or another private address outside the allowed
  set
- **THEN** the connection is denied

#### Scenario: LiteLLM is reachable

- **WHEN** the gateway calls the in-cluster LiteLLM Service on port 4000
- **THEN** the connection is allowed by the policy and bypasses the proxy

#### Scenario: The OIDC issuer is reachable

- **WHEN** the Webapp starts a login and fetches dex's discovery document
- **THEN** the request to the issuer hostname is allowed by the policy

### Requirement: Health is the supervised gateway service

Liveness, readiness and startup SHALL probe the s6-supervised gateway service
(`/command/s6-svstat /run/service/main-hermes`), and readiness SHALL additionally require the Webapp
listener to answer on port 9120. `hermes gateway status` SHALL NOT be the probe: it is accurate but
takes about 35 seconds inside this Pod, and it reports the process rather than channel connectivity,
so nothing is lost by asking s6 directly.

#### Scenario: A dead gateway is not ready

- **WHEN** the supervised gateway service is down
- **THEN** readiness fails
