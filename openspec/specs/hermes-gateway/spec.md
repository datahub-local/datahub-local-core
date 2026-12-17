# hermes-gateway Specification

## Purpose

Run Hermes Agent as this cluster's chat-driven agent gateway: one Deployment in the `automation`
namespace, sandboxed by gVisor and the restricted Pod Security profile, reachable only through an
OIDC-gated gateway Webapp, wired to one Slack channel and to the namespace's Sympozium MCP servers, with
in-cluster LiteLLM as the only model path and all state on a single Longhorn volume.

## Requirements

### Requirement: The gateway runs the upstream image through a pinned chart

The release SHALL use `oci://ghcr.io/jyje/hermes-agent-helm/hermes-agent` at chart version `1.22.0`
and image tag `v0.22.5`. It SHALL NOT build, patch, or vendor the agent source, and SHALL NOT
require a custom session driver.

#### Scenario: No build step is involved

- **WHEN** the release is rendered
- **THEN** the workload uses `nousresearch/hermes-agent:v0.22.5`
- **AND** no image build, patch layer, or in-repo agent source is involved

#### Scenario: An upgrade is deliberate

- **WHEN** the chart or image pin changes
- **THEN** the chart version and image tag change together in `values/_version.yaml`

### Requirement: The gateway runs under gVisor

The Pod SHALL set `runtimeClassName: gvisor`. The browser toolset SHALL stay disabled until a
browser launch and a page read are proven under that runtime.

#### Scenario: The Pod is admitted with the sandbox runtime

- **WHEN** the Pod spec is inspected
- **THEN** `runtimeClassName` is `gvisor`
- **AND** the gateway answers a model turn while running under it

#### Scenario: The Pod lands on a node with a monotonic clock

- **WHEN** the Pod is scheduled
- **THEN** `nodeSelector` names `datahublocal-amd-1`, whose clocksource is `tsc`
- **AND** it is not placed on `datahublocal-amd-2`, where the kernel blacklists the TSC
  (`available_clocksource` is `hpet acpi_pm` only) and gVisor's sandbox clock jumps backwards by up
  to 1.6 s — enough to abort the dashboard's Node TUI in `GetNowUint64`'s monotonicity check, which
  measured 53 of 800 `node` starts on that node

### Requirement: The Pod runs the restricted security profile

The release SHALL layer the chart's hardened profile: `runAsNonRoot: true` with the image's `hermes`
uid/gid `10000`, `readOnlyRootFilesystem: true`, size-bounded memory `emptyDir`s at `/run` and
`/tmp`, `allowPrivilegeEscalation: false`, all capabilities dropped, and `RuntimeDefault` seccomp.
The service-account token SHALL NOT be mounted. `/run` SHALL remain writable and executable, because
s6-overlay's init runs from it. One init container SHALL run as uid 0 solely to take ownership of the
`/opt/data` mountpoint, with every capability dropped but `CHOWN` and the root filesystem read-only.

#### Scenario: The gateway is not root

- **WHEN** the running gateway is inspected
- **THEN** its process runs as uid 10000
- **AND** the container has no added capabilities and no service-account token

#### Scenario: The root filesystem is read-only

- **WHEN** the rendered Pod spec is inspected
- **THEN** the main container sets `readOnlyRootFilesystem: true`
- **AND** `/run` and `/tmp` are the only writable memory-backed mounts besides `/opt/data`

### Requirement: MCP tools are the namespace's own Sympozium servers

`config.mcp_servers` SHALL register the namespace's Sympozium MCP servers as HTTP MCP endpoints on
port 8080, and the NetworkPolicy SHALL allow egress to the `app.kubernetes.io/name: mcpserver` pods
on that port. Seven of them are the shared `…-mcp-*` Services the Sympozium agents already
use; their stdio bridge speaks MCP over HTTP and needs no credential the Deployments do not already
mount. The `slack` entry is a tool surface on top of the built-in channel, which keeps its own Socket
Mode connection.

The seventh, `firecrawl`, SHALL point at a dedicated
`…-mcp-firecrawl-http` Service running `ghcr.io/firecrawl/firecrawl-mcp-server` in its own
stateless HTTP mode, which proxies the self-hosted Firecrawl API in `data`. It SHALL expose only the
scrape, search and map tools through the server's `tools.include` filter, and SHALL need no Firecrawl
account key. Like `github`, it SHALL bypass the stdio bridge, because the bridge forwards
each client's `initialize` to one long-lived child and misroutes this server's replies. The gateway
SHALL disable the native `web` and `browser` toolsets on every platform through
`config.agent.disabled_toolsets`, so those tools are not offered on Slack, CLI, dashboard or cron
surfaces. Slack SHALL be reached through the egress proxy, whose allowlist carries `.slack.com`;
there SHALL be no direct public rule for it.

`github` SHALL instead point at a dedicated `…-mcp-github` Service running the upstream
server in its `http` mode, because the bridge re-sends `initialize` to a long-lived child and
`github-mcp-server` v2 rejects the duplicate. Nothing in that pod SHALL hold a credential: a proxy
sidecar on the Service port SHALL mint the manager App's installation token per request and add the
`Authorization` header, since `http` mode ignores an environment token. The server SHALL listen on
loopback only, and its `github` toolset SHALL exclude `create_repository`, `fork_repository`,
`delete_repository`, `delete_file` and `merge_pull_request`.

The catalog entry `mcp-github` SHALL point at that same Service over `http` rather than run its own
`stdio` instance, so agents and the gateway authenticate as one identity and no personal access
token reaches a pod.

#### Scenario: The agent discovers the namespace's tools

- **WHEN** the gateway enumerates MCP tools
- **THEN** every registered server completes the MCP handshake and reports its tools

#### Scenario: github uses its own transport

- **WHEN** the gateway connects to `github`
- **THEN** it reaches the dedicated HTTP instance rather than the shared stdio bridge
- **AND** the request carries the token from the Pod environment

#### Scenario: Firecrawl is reachable through the bridge

- **WHEN** the gateway connects to `firecrawl`
- **THEN** it reaches the bridge in its own namespace on 8080
- **AND** a scrape returns page markdown from the self-hosted API in `data`

#### Scenario: Firecrawl replaces the native web tools

- **WHEN** the gateway's tool list is read for any platform
- **THEN** `web` and `browser` are absent
- **AND** only the three included Firecrawl tools are registered from `firecrawl`
- **AND** Slack still receives events, through the egress proxy

#### Scenario: MCP is the only in-namespace egress besides LiteLLM

- **WHEN** the agent connects to any other Service in this namespace
- **THEN** the NetworkPolicy denies it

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

### Requirement: The model path is the cluster LiteLLM endpoint

The agent SHALL use a custom provider with `base_url` pointing at LiteLLM's `/v1` endpoint, the key
from `OPENAI_API_KEY`, and model alias `deepseek-v4.1-flash`. It SHALL NOT call a public
model API directly.

#### Scenario: A turn is served by LiteLLM

- **WHEN** a message reaches the agent
- **THEN** the request is served by in-cluster LiteLLM
- **AND** the reply is delivered back to Slack

### Requirement: Slack is restricted to the owner and to one channel

The gateway SHALL enable Slack through `SLACK_BOT_TOKEN` and `SLACK_APP_TOKEN`, with
`GATEWAY_ALLOW_ALL_USERS=false`, `SLACK_ALLOWED_USERS` containing only `U08RV08387L`, and
`SLACK_ALLOWED_CHANNELS` plus `SLACK_FREE_RESPONSE_CHANNELS` containing `#agentic-coding`
(`C0CDNTM4GTH`) and `#agentic-hermes` (`C0CBX92B6PQ`), so plain messages in either are answered
without an @mention.

That channel is private, so the app SHALL be a member of it, subscribe to `message.groups`
and grant `groups:history`; without membership no event arrives, and without both of those a plain
message produces no event. The app SHALL be a dedicated one
with its own bot and app-level tokens in `hermes-slack-token`, because Slack delivers each event to
one of an app's Socket Mode connections: the `@homelab` app is held by Sympozium's channel responder,
which received and dropped the gateway's messages. Reinstalling an app to add a scope rotates its bot
token, so the Secret SHALL be updated and the Pod restarted.

#### Scenario: An unlisted user is ignored

- **WHEN** a Slack user outside the allowlist messages the bot
- **THEN** no agent turn runs

#### Scenario: A message in the scoped channel is answered

- **WHEN** the owner posts a plain message in `#agentic-coding`
- **THEN** the gateway logs `inbound message: platform=slack`, opens a `source=slack` session, and
  replies in the channel

#### Scenario: Another channel is ignored

- **WHEN** the bot is mentioned in a channel other than `#agentic-coding` or `#agentic-hermes`
- **THEN** no agent turn runs, because `SLACK_ALLOWED_CHANNELS` is set

### Requirement: Inbound Slack messages are acknowledged with a reaction

Every inbound Slack message SHALL get an `:eyes:` reaction before channel, mention and authorisation
gating, so a message that produces no turn is still visibly acknowledged. Hermes's built-in lifecycle
reaction covers only DMs and @mentions — it swaps `:eyes:` for `:white_check_mark:` or `:x:` when a
tracked turn ends — so the broader ack comes from the `slack-eyes-ack` plugin.

The plugin's two files SHALL ship as a ConfigMap mounted over `/opt/data/plugins/slack-eyes-ack`,
because values cannot carry files and the gateway scans that directory only at startup, and
`config.plugins` SHALL select it with `plugins.entries.slack-eyes-ack.settings.emoji: eyes`. The app
needs `reactions:write`.

#### Scenario: A plain channel message is acknowledged

- **WHEN** the owner posts a plain message in `#agentic-coding`
- **THEN** the message carries `:eyes:` while the turn runs
- **AND** the plugin log line `every inbound Slack message now gets :eyes: before gating` appears once
  per gateway start

#### Scenario: A dropped message is still acknowledged

- **WHEN** a message arrives that the channel or user gate will drop
- **THEN** it still receives `:eyes:`, because the reaction is added before gating

### Requirement: State is single-writer and survives restarts

The release SHALL use one replica, the chart's `Recreate` strategy, and a persistent volume mounted
at `/opt/data`. Values requesting more than one replica with persistence SHALL be rejected or
refused at review.

#### Scenario: A rollout does not share the state directory

- **WHEN** the release is upgraded
- **THEN** the old Pod terminates before the new one mounts `/opt/data`

### Requirement: The state volume is backed up through Hermes' own archive

The `data` volume SHALL be included in the daily Velero filesystem backup, and that backup SHALL run
a pre-hook writing `hermes backup -o /opt/data/backups/hermes-backup-<timestamp>.zip -k 3` first,
because a raw copy of a live `HERMES_HOME` can tear a WAL-mode SQLite database. The hook SHALL be
bounded by a 15-minute timeout. Hermes' archive snapshots `*.db` through `sqlite3.backup()` and skips
its own `backups/` directory, so the hook does not nest archives.

#### Scenario: A daily backup holds a consistent archive

- **WHEN** the daily filesystem backup runs
- **THEN** the pre-hook exits only after writing a database-consistent zip under `/opt/data/backups`
- **AND** earlier `hermes-backup-*.zip` files beyond the newest three are pruned by `-k 3`

### Requirement: Health is the supervised gateway service

Liveness, readiness and startup SHALL probe the s6-supervised gateway service
(`/command/s6-svstat /run/service/main-hermes`), and readiness SHALL additionally require the Webapp
listener to answer on port 9120. `hermes gateway status` SHALL NOT be the probe: it is accurate but
takes about 35 seconds inside this Pod, and it reports the process rather than channel connectivity,
so nothing is lost by asking s6 directly.

#### Scenario: A dead gateway is not ready

- **WHEN** the supervised gateway service is down
- **THEN** readiness fails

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
