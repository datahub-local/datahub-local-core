# opendesign Specification

## Purpose

The OpenDesign design workspace in `automation`: its daemon and OIDC-backed UI, its
HTTP-wrapped MCP sidecar and OpenCode registration, its network boundary, health
probes and database-consistent state backup.

## Requirements

### Requirement: OpenDesign runs as one pod with a read-only MCP sidecar

The `automation` namespace SHALL run `{{ .Values.release_name }}-automation-opendesign`
on `bjw-s-labs/app-template` with one `Recreate` Deployment, one `main` container
from `ghcr.io/nexu-io/od` pinned by tag in `values/_version.yaml`, and one `mcp`
sidecar from `supercorp/supergateway` at the existing pin. The sidecar SHALL mount
the same OpenDesign image read-only as an image volume at `/od` and run
`supergateway --stdio "node /od/app/apps/daemon/dist/cli.js mcp --daemon-url http://127.0.0.1:7456"`
exposing Streamable HTTP `/mcp` on 8080. The daemon SHALL listen on
`0.0.0.0:7456` with `OD_DATA_DIR=/data`, one workload, one replica, and a
restricted security context: the daemon as uid/gid 1001, the sidecar as uid/gid
1000 (`node`), both with a read-only root filesystem, no privilege escalation, all
capabilities dropped, `RuntimeDefault` seccomp and no service-account token.

#### Scenario: Both containers run in one pod

- **WHEN** the rendered Deployment is inspected
- **THEN** one Pod runs `main` (daemon) and `mcp` (supergateway)
- **AND** the `mcp` container mounts the OpenDesign image at `/od` and `/tmp` only
- **AND** the `main` container mounts `/data`, `/tmp` and the backup script

#### Scenario: Auth stays enabled for the daemon

- **WHEN** the daemon environment is inspected
- **THEN** `OD_API_TOKEN` is the derived value, never empty and never `OD_DISABLE_API_AUTH`
- **AND** the pod binds `0.0.0.0:7456`

### Requirement: State is durable and backed up consistently

The daemon's state SHALL live on one 10Gi Longhorn `ReadWriteOnce` claim mounted at
`/data`, on a single replica with `Recreate` rollout. The Pod SHALL carry
`backup.velero.io/custom-backup-daily-fs: "true"` and annotate that claim as
`backup.velero.io/backup-volumes: data`. A pre-hook SHALL run
`node /app/apps/daemon/dist/opendesign-backup.mjs` inside the `main` container to
snapshot `/data/app.sqlite` through SQLite's backup API to
`/data/backups/opendesign-backup-<timestamp>.sqlite` atomically, keep the newest
three, exit 0 when no database exists, and exit non-zero when the copy fails.

#### Scenario: A backup holds a consistent database

- **WHEN** the daily filesystem backup runs
- **THEN** the pre-hook exits only after writing a complete snapshot under `/data/backups`
- **AND** the snapshot passes `pragma integrity_check`
- **AND** snapshots beyond the newest three are removed

#### Scenario: A rollout does not share the volume

- **WHEN** the release is updated
- **THEN** the old Pod stops before the new one mounts the `ReadWriteOnce` claim

### Requirement: The UI is published behind dex and injected Basic auth

The release SHALL publish `https://automation-opendesign.<gateway_hostname>` through
one Traefik `IngressRoute` to the Service's `http` port (7456), with the shared
`security/oauth2-proxy-auth` middleware, the `/oauth2/` route, and a homepage tile.
A Traefik `headers` middleware SHALL inject
`Authorization: Basic base64("open-design:<derived token>")`, the same derived token
as `OD_API_TOKEN`. `OD_ALLOWED_ORIGINS` and `OD_PUBLIC_BASE_URL` SHALL name that
public URL. No new Secret SHALL be created.

#### Scenario: Anonymous access is redirected

- **WHEN** the public origin is opened without a session
- **THEN** oauth2-proxy redirects to dex
- **AND** no request reaches the daemon unauthenticated

#### Scenario: The signed-in user gets the UI

- **WHEN** the dex login completes
- **THEN** Traefik forwards the Basic credential to the daemon
- **AND** the UI loads without a browser prompt and its API calls succeed

### Requirement: Network access is least-privilege

`automation` SHALL select the OpenDesign Pod with native NetworkPolicies: ingress
to 7456 from `10.42.0.0/16` and `192.168.31.0/24`, ingress to 8080 only from the
OpenCode `server` Pod, and egress only DNS to `kube-system/kube-dns`. The OpenCode
`server` egress policy SHALL admit the OpenDesign Pod on 8080.

#### Scenario: Only Traefik and OpenCode reach the pod

- **WHEN** a Pod outside those selectors connects to 7456 or 8080
- **THEN** the NetworkPolicy denies it

#### Scenario: OpenCode reaches the MCP sidecar

- **WHEN** the OpenCode `server` Pod connects to the OpenDesign Service on 8080
- **THEN** the egress and ingress policies both admit the call

### Requirement: OpenDesign is registered as an MCP server in OpenCode

The OpenCode `server` Deployment SHALL set `OPENCODE_CONFIG_CONTENT` to a JSON
document registering the remote MCP server `open-design` at
`http://{{ .Values.release_name }}-automation-opendesign.automation.svc.cluster.local:8080/mcp`
with `oauth: false` and startup/catalog/execution timeouts 30s/60s/300s, plus an
allow permission rule for `open-design_*`. The deployment SHALL NOT bake the server
into the adapter image or rebuild it. The existing Firecrawl, Kubernetes and n8n
servers and the adapter's other configuration SHALL remain in effect.

#### Scenario: OpenCode sees the server without losing the others

- **WHEN** the rendered OpenCode configuration is loaded by OpenCode v2
- **THEN** `mcp.servers` contains `open-design`, `fc`, `k8s` and `n8n`
- **AND** the `open-design` permission rule allows its tools

#### Scenario: Tools carry the server name

- **WHEN** OpenCode exposes OpenDesign's tools to the model
- **THEN** their actions are named `open-design_<tool>`
- **AND** a tool call reaches the OpenDesign daemon and returns project data

### Requirement: Health reflects both containers

The `main` container SHALL probe `GET /api/health` on 7456 with startup, readiness
and liveness. The `mcp` container SHALL probe `GET /healthz` on 8080 answered by
supergateway while the gateway process is alive; a failed session child is
retried by the OpenCode MCP client, and the per-request probe (`--healthCheck
server`) SHALL NOT be used because it spawns a new stdio server for every probe.

#### Scenario: A slow first start is not killed

- **WHEN** the daemon is still registering bundled plugins on first start
- **THEN** the startup probe keeps the container alive
- **AND** readiness stays false until `/api/health` succeeds

#### Scenario: A dead gateway is reported

- **WHEN** the supergateway process exits
- **THEN** `/healthz` fails and the readiness/liveness probe fails
