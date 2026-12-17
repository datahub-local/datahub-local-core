# Spec Delta

## REMOVED Requirements

### Requirement: The only inbound surface is the OIDC-gated gateway Webapp

**Reason**: oauth2-proxy now gates the browser origin; the Webapp keeps only the non-interactive
session-token gate fed by Traefik.

**Migration**: Use "The only inbound surface is the oauth2-proxy-gated gateway Webapp" below.

### Requirement: The Webapp signs in through dex at its own public URL

**Reason**: The Webapp's own Dex OIDC client was the source of HTTP 400 on stale callbacks and
expired native logins; oauth2-proxy now performs the browser sign-in.

**Migration**: Use "The Webapp accepts the Traefik-forwarded session token" below.

### Requirement: The dex client names the Webapp callback

**Reason**: The Webapp no longer owns a Dex client; oauth2-proxy uses its own client and callback
in the bootstrap repository.

**Migration**: The owner registers the oauth2-proxy Dex static client outside this repository.

### Requirement: Egress is DNS, LiteLLM, MCP, the egress proxy, and dex

**Reason**: The Webapp no longer calls dex; only oauth2-proxy does, and it runs in `security`.

**Migration**: Use "Egress is DNS, LiteLLM, MCP, and the egress proxy" below.

## ADDED Requirements

### Requirement: The only inbound surface is the oauth2-proxy-gated gateway Webapp

The release SHALL run the gateway's Webapp (`config.webapp.enabled: true`) on `0.0.0.0:9120` and
expose it through one Traefik `IngressRoute` at `automation-hermes.<gateway_hostname>`, backed by the
Service's named `webapp` port. The Host route SHALL carry the shared
`security/oauth2-proxy-auth` middleware, and `/oauth2/` SHALL route to the `oauth2-proxy` Service
in `security`. The deprecated `hermes dashboard` listener SHALL stay off
(`dashboard.enabled: false`), so no `HERMES_DASHBOARD` variable is rendered. The API server SHALL stay
on `127.0.0.1` and the webhook receiver disabled, so the Webapp is the only off-loopback listener.

#### Scenario: The Webapp is the only route

- **WHEN** cluster resources for the release are listed
- **THEN** there is exactly one IngressRoute, pointing at the Service's `webapp` port
- **AND** its Host rule uses `security/oauth2-proxy-auth` and its `/oauth2/` route targets the
  `oauth2-proxy` Service in `security`
- **AND** no listener other than the Webapp binds a non-loopback address
- **AND** the Deployment renders no `HERMES_DASHBOARD` environment variable

#### Scenario: An anonymous browser is sent to oauth2-proxy sign-in

- **WHEN** `https://automation-hermes.<gateway_hostname>/` is opened without an oauth2-proxy session
- **THEN** Traefik sends the request through oauth2-proxy to dex
- **AND** the Webapp receives no unauthenticated request

#### Scenario: An expired oauth2-proxy session returns through sign-in

- **WHEN** the oauth2-proxy session has expired and the owner signs in again
- **THEN** the callback is handled by oauth2-proxy's `/oauth2/` route
- **AND** the browser lands on the Webapp without an HTTP 400, a Hermes login redirect or a login
  loop

#### Scenario: Hermes Desktop connects with its session token

- **WHEN** Hermes Desktop connects with the deployment session token in `X-Hermes-Session-Token`
  and `/api/ws?token=`
- **THEN** those requests reach the Webapp without an oauth2-proxy browser cookie
- **AND** Hermes verifies the token itself before serving them

#### Scenario: Nothing else reaches the pod

- **WHEN** a connection to port 9120 arrives from an address outside Traefik's node network and the
  pod CIDR
- **THEN** the NetworkPolicy denies it

#### Scenario: Every Traefik replica can reach the Webapp

- **WHEN** Traefik on a node other than the one hosting the Pod forwards a request to port 9120
- **THEN** the request is admitted, because a gVisor sandbox sees such a peer SNATed to the pod
  network's gateway address rather than the node address

### Requirement: The Webapp accepts the Traefik-forwarded session token

The Webapp SHALL NOT configure `config.dashboard.oauth.self_hosted` or render
`HERMES_DASHBOARD_OIDC_CLIENT_SECRET`. It SHALL keep `config.webapp.public_url` and
`config.dashboard.trusted_proxies`, and provision `HERMES_DASHBOARD_SESSION_TOKEN` so the bundled
non-interactive `session-token` provider satisfies the fail-closed gate. A Traefik `headers`
middleware on the oauth2-proxy-gated route SHALL inject `X-Hermes-Session-Token` with the same
derived value and strip `Cookie`, so only requests oauth2-proxy admitted carry it, a stale Hermes
cookie cannot shadow it, and the Webapp never redirects to a login or callback page.

#### Scenario: The browser needs no Webapp login

- **WHEN** an oauth2-proxy-authenticated request reaches the Webapp
- **THEN** Traefik supplies `X-Hermes-Session-Token` and the Webapp serves the page
- **AND** `/api/status` reports `auth_required: true` with `session-token` among `auth_providers`
- **AND** no `self-hosted` provider or OIDC callback is rendered

#### Scenario: Direct requests still fail closed

- **WHEN** a request reaches the Webapp without the injected header
- **THEN** the session-token provider rejects it

### Requirement: Egress is DNS, LiteLLM, MCP, and the egress proxy

The chart's NetworkPolicy SHALL stay enabled and its `/spec/egress` list SHALL be replaced by a
`jsonPatch` in `releases/automation/values/_kustomize.yaml.gotmpl`, because the chart template always
emits either `0.0.0.0/0` except RFC1918 or an allow-all and has no "no internet" switch; a strategic
merge would keep the public rule, so the patch replaces the list.

Egress SHALL allow DNS to `kube-system`'s kube-dns, the `app.kubernetes.io/name: mcpserver` pods on
8080, LiteLLM on 4000, and the `security` egress proxy on 3128. No rule SHALL allow a general public
address or dex, because the Webapp no longer calls the issuer. Ingress SHALL stay limited to the
Webapp listener on 9120 from Traefik's node network and the pod CIDR.

The gateway SHALL set `HTTP_PROXY` and `HTTPS_PROXY` to the proxy Service and `NO_PROXY` to the
cluster and gateway-host suffix, so LiteLLM, the MCP pods and the API server bypass the proxy while
Slack, GitHub and PyPI go through it.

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

#### Scenario: The Webapp has no dex client

- **WHEN** the rendered Pod and its egress policy are inspected
- **THEN** the Pod renders no dex OIDC client env and the policy has no `192.168.31.0/24` rule

## MODIFIED Requirements

### Requirement: Credentials come from existing secrets by reference

The Pod SHALL consume `OPENAI_API_KEY` from `litellm-auth-credentials`, the Slack tokens from
`hermes-slack-token`, and `GITHUB_PERSONAL_ACCESS_TOKEN` from `mcp-github-token` through
`extraEnvFrom`. The chart's own `env` map SHALL carry no credential: its only entry is
`OPENAI_API_KEY: null`, which deletes the chart's `sk-REPLACE_ME` default so the `extraEnvFrom` source
wins the duplicate name. The LiteLLM key SHALL NOT appear in a values file, a ConfigMap, or a
rendered manifest. The Webapp session token SHALL be derived from the shared value already used by
the other dex clients in `/helm-values/security.yaml`, reach the Pod as
`HERMES_DASHBOARD_SESSION_TOKEN`, and reach the Traefik middleware as the same derived
`X-Hermes-Session-Token`; neither it nor the Dex client secret SHALL appear in `config.yaml`. The
GitHub token SHALL reach the `github` header only through that environment expansion.

#### Scenario: No credential is rendered

- **WHEN** the Helm output is searched for key material
- **THEN** the LiteLLM key appears only as a secret reference
- **AND** the GitHub token appears only as `${env:GITHUB_PERSONAL_ACCESS_TOKEN}`
- **AND** the only rendered credential is the session token derived from the shared dex client
  secret, which is not this repository's to hold; no dex client secret is passed to the Pod
