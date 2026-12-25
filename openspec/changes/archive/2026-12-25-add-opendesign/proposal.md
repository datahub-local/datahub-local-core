# Proposal

## Why

`datahub-local/datahub-local#153` asks for OpenDesign in the homelab. OpenDesign
(`nexu-io/open-design`) is the local-first design workspace whose UI shows projects
and artifacts, and whose `od mcp` stdio server lets a coding agent read and write
those project files as structured tools.

OpenDesign's image deliberately ships no coding-agent CLI and its MCP server is
stdio-only. The deployment therefore has to keep the daemon's own auth, expose it to
OpenCode through a Streamable HTTP bridge, and keep the project state on a durable
volume that is snapshotted consistently.

## What Changes

- Add `{{ .Values.release_name }}-automation-opendesign` to `releases/automation/`
  on `bjw-s-labs/app-template`: one `Recreate` Deployment with the **main** daemon
  (`ghcr.io/nexu-io/od`, pinned multi-arch tag) and an **mcp** sidecar
  (`supercorp/supergateway`, reusing the existing pin) that wraps
  `node /od/app/apps/daemon/dist/cli.js mcp --daemon-url http://127.0.0.1:7456` as
  Streamable HTTP at `/mcp` on 8080. The sidecar reads the CLI from the same OCI
  image mounted read-only through an image volume.
- Store daemon state on a 10Gi Longhorn `ReadWriteOnce` claim at `/data`
  (`OD_DATA_DIR`), one replica, with the daily Velero filesystem backup label and a
  pre-hook that snapshots `app.sqlite` through SQLite's backup API before the copy.
- Use the OpenCode auth approach: derive `OD_API_TOKEN` from the shared
  Dex client secret (`sha256 | trunc 32`), bind the daemon off-loopback, and publish
  `https://automation-opendesign.<gateway_hostname>` through Traefik with the shared
  `security/oauth2-proxy-auth` middleware plus a headers middleware injecting
  `Authorization: Basic open-design:<token>`. No extra Secret is created.
- Restrict the pod with a native NetworkPolicy: ingress to 7456 from Traefik/LAN,
  ingress to 8080 only from the OpenCode server Pod, and egress DNS only.
- Add the OpenDesign MCP server to the existing OpenCode `server` Deployment with
  `OPENCODE_CONFIG_CONTENT` (v2 merges it over the baked `/etc/opencode/opencode.json`)
  and admit the OpenDesign Pod on 8080 in the server's egress policy. The OpenCode
  adapter image is unchanged.
- Add a homepage entry, the MCP server registration in OpenCode, and the
  `openspec` spec delta under `add-opendesign`.

Not changed: OpenDesign's own in-UI agent runtimes (no Codex/Claude/OpenCode CLI is
baked into its image, and no BYOK provider is configured), the OpenCode adapter
image, LiteLLM, `/helm-values/security.yaml`, and the other releases.

## Capabilities

### New Capabilities

- `opendesign`: the daemon pod and state volume, auth and ingress, MCP sidecar and
  OpenCode registration, network boundary, health probes and backup snapshot.

### Modified Capabilities

_None._ The OpenCode change is an additional MCP server and one egress rule; the
capability delta lives in the new `opendesign` spec.

## Impact

- `releases/automation/values/opendesign.yaml.gotmpl` — new release values.
- `releases/automation/files/scripts/opendesign/opendesign-backup.mjs` — new
  backup snapshot hook.
- `releases/automation/helmfile.yaml.gotmpl` — add the release; make opencode
  depend on it.
- `releases/automation/values/opencode.yaml.gotmpl` — mount the MCP config through
  `OPENCODE_CONFIG_CONTENT` and admit the OpenDesign Pod on 8080.
- `values/_version.yaml` — pin `ghcr.io/nexu-io/od: 0.27.4`.
- No new Secret, no image build, no new database or cache.
- One new Longhorn PVC (10Gi) included in the existing daily Velero backup.
