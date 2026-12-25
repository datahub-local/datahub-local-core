# Design

## Context

OpenDesign `0.27.4` (`ghcr.io/nexu-io/od`) is an Express daemon with a Next.js
static export, both served on `OD_PORT` (default `7456`). State is SQLite
(`app.sqlite`, WAL mode) plus project files under `OD_DATA_DIR`; the image's
default is `/app/.od` and its uid/gid is `1001`.

Verified on 2026-12-25 against the `0.27.4` image:

- The image binds loopback unless `OD_BIND_HOST=0.0.0.0`, and refuses to start
  with `OD_API_TOKEN` unset in that mode.
- `OD_API_TOKEN` authorizes `/api/*` as `Authorization: Bearer <token>` or HTTP
  Basic `open-design:<token>`; loopback peers bypass it. `/api/health` is open.
- The image intentionally does not bundle agent CLIs, and `od mcp` is stdio.
  `od mcp` connects to the daemon over HTTP; its daemon URL is supplied by
  `--daemon-url` and it sends no bearer token, so it is only usable from a
  loopback peer (same Pod network namespace).
- `od mcp` exits after 30 minutes idle unless `OD_MCP_STDIO_IDLE_EXIT_MS=0`.
- The image publishes `linux/amd64` and `linux/arm64`.

The `automation` namespace already holds the agent workloads and the Traefik auth
pattern from OpenCode (`security/oauth2-proxy-auth` plus a headers middleware that
injects the service's Basic credential).

## Decisions

### 1 — the MCP sidecar reads the CLI from the same image

The daemon and the MCP server must share the Pod network namespace so `od mcp`'s
loopback connection keeps the daemon's own token auth active. The sidecar cannot
run `od mcp` from its own image, and rebuilding upstream is not wanted. The Pod
therefore mounts the `ghcr.io/nexu-io/od` image a second time as a read-only
**image volume** at `/od` and runs `supergateway` with:

```
--stdio "node /od/app/apps/daemon/dist/cli.js mcp --daemon-url http://127.0.0.1:7456"
--outputTransport streamableHttp --stateful --port 8080 --host 0.0.0.0
--healthEndpoint /healthz
```

`supergateway` is the same tool already pinned for the postgres MCP server.
Its `/healthz` answers while the gateway process is alive; the daemon's
`/api/health` covers the API and UI. `--healthCheck server` is deliberately not
used: in stateful stdio mode it starts and stops a fresh MCP process on every
probe (cached for ten seconds), which would spawn a Node process continuously.
A failed session child is visible to OpenCode, which reconnects on the next
call.

The alternative — disabling daemon auth with `OD_DISABLE_API_AUTH=1` — was
rejected: the daemon's API token is the credential Traefik injects for the browser,
and disabling it would leave only the network boundary between the OpenCode Pod and
an unauthenticated daemon.

### 2 — auth follows the OpenCode pattern

`OD_API_TOKEN` is derived from `.StateValues.security_github_client_secret` with
`sha256 | trunc 32`, exactly as OpenCode derives its server password and the n8n
bearer. A Traefik `headers` middleware injects
`Authorization: Basic base64("open-design:<token>")` after oauth2-proxy has
identified the user, so the browser never sees a prompt. `OD_ALLOWED_ORIGINS` and
`OD_PUBLIC_BASE_URL` name the public origin so the daemon's origin check and
generated links match the Ingress hostname. No new Secret is minted.

### 3 — one pod, Recreate, one backed-up volume

The daemon and MCP sidecar run in one `Recreate` Deployment: the SQLite database
has one writer and the sidecar depends on the same Pod namespace. A 10Gi Longhorn
`ReadWriteOnce` claim mounts at `/data` (`OD_DATA_DIR=/data`); UID/GID and
`fsGroup` are `1001` for the daemon and `1000` for the supergateway image's `node`
user, with a read-only root filesystem, all capabilities dropped and `/tmp` a
size-bounded `emptyDir`.

The Pod carries `backup.velero.io/custom-backup-daily-fs: "true"` and
`backup.velero.io/backup-volumes: data`. Because `app.sqlite` runs in WAL mode, a
raw copy can tear; the pre-hook runs `opendesign-backup.mjs` in the main container,
which uses `better-sqlite3`'s SQLite backup API (mounted from a ConfigMap at
`/app/apps/daemon/dist/`, so module resolution finds the image's
`better-sqlite3`) to write `backups/opendesign-backup-<timestamp>.sqlite` atomically
and keep the newest three. A missing database exits 0; a failed copy exits non-zero
so Velero marks the backup `PartiallyFailed`.

### 4 — network boundary

One native NetworkPolicy pair selects the OpenDesign Pod:

- Ingress to 7456 from `10.42.0.0/16` and `192.168.31.0/24` (Traefik's host
  network and the LAN), as on the other published workloads.
- Ingress to 8080 only from the OpenCode `server` Pod (`controller=server`,
  `instance=…-automation-opencode`).
- Egress only DNS to `kube-system/kube-dns`; the daemon needs no public network for
  serving projects and the MCP sidecar talks to loopback. OpenCode's server egress
  policy gains an explicit selector for this Pod on 8080 beside the `mcpserver`
  selector.

### 5 — OpenCode registers the MCP server through its config overlay

The OpenCode v2 server loads `OPENCODE_CONFIG_CONTENT` as an inline config document
merged with `/etc/opencode/opencode.json`; the existing `mcp.servers` entries stay
present and permission rules concatenate. The `automation/opencode` Deployment sets:

```json
{
  "mcp": {
    "servers": {
      "open-design": {
        "type": "remote",
        "url": "http://…-automation-opendesign.automation.svc.cluster.local:8080/mcp",
        "oauth": false,
        "timeout": { "startup": 30000, "catalog": 60000, "execution": 300000 }
      }
    }
  },
  "permissions": [{ "action": "open-design_*", "resource": "*", "effect": "allow" }]
}
```

The server key keeps its hyphen, so OpenCode names its actions
`open-design_<tool>` (for example `open-design_list_projects`). This avoids an
adapter image rebuild just to add a cluster-specific MCP URL; the image stays the
owner of models, LiteLLM, skills and the existing three MCP servers.

The server's own in-UI generation is out of scope: the upstream image carries no
agent CLI and no provider key is wired. The MCP surface (list/read/write projects
and artifacts) works against the daemon; `start_run` will report no installed
agents until one is added deliberately.
