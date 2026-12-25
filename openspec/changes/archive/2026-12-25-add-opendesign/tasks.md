# Tasks

## 1. Release and image pin

- [x] 1.1 Add `ghcr.io/nexu-io/od: 0.27.4` to `values/_version.yaml` under
      `container_image_version`; verified the tag is multi-arch (`linux/amd64`,
      `linux/arm64`).
- [x] 1.2 Add `{{ .Values.release_name }}-automation-opendesign` to
      `releases/automation/helmfile.yaml.gotmpl` on `app-template`, and make the
      `opencode` release `needs` it.
- [x] 1.3 Write `releases/automation/values/opendesign.yaml.gotmpl`: one `Recreate`
      Deployment with the `main` daemon (`ghcr.io/nexu-io/od`, uid/gid 1001) and
      the `mcp` supergateway sidecar (uid/gid 1000), `/data` on a 10Gi Longhorn RWO
      claim, the image volume for `/od`, `/tmp` emptyDir, restricted security
      contexts, HTTP probes (gateway health on `/healthz`), `service.main` on
      7456/8080, NetworkPolicies, IngressRoute and Basic headers middleware.
- [x] 1.4 Add the OpenDesign OIDC/auth route at
      `automation-opendesign.<gateway_hostname>` with homepage annotations and a
      headers middleware injecting `Basic open-design:<derived token>`; set
      `OD_API_TOKEN`, `OD_ALLOWED_ORIGINS`, `OD_PUBLIC_BASE_URL`.

## 2. Backup snapshot

- [x] 2.1 Add `releases/automation/files/scripts/opendesign/opendesign-backup.mjs`
      using `better-sqlite3`'s backup API, mounted at
      `/app/apps/daemon/dist/opendesign-backup.mjs` through a ConfigMap.
- [x] 2.2 Label the Pod `backup.velero.io/custom-backup-daily-fs: "true"` and
      annotate `/data` plus the Velero pre-hook (container `main`, 15m timeout, keep
      newest three snapshots).
- [x] 2.3 Verify the snapshot script against a live `app.sqlite` copy: integrity
      check `ok` and a consistent snapshot written under `/data/backups`.

## 3. OpenCode MCP configuration

- [x] 3.1 Add `OPENCODE_CONFIG_CONTENT` to the OpenCode `server` container with the
      `open-design` remote MCP server (`/mcp` on the OpenDesign Service, timeout
      30s/60s/300s) and the `open-design_*` permission rule; verify the rendered
      JSON and that existing `mcp.servers` and permissions merge in a standalone
      OpenCode server.
- [x] 3.2 Add the OpenDesign Pod selector on port 8080 to the OpenCode server
      egress NetworkPolicy, and restrict OpenDesign ingress on 8080 to the OpenCode
      server Pod.

## 4. Render and validate

- [x] 4.1 Run `helmfile -l name=datahub-local-core-automation-opendesign template`
      in `releases/automation` and inspect the manifests: two containers, PVC,
      image volume, ConfigMap mount, probes, NetworkPolicies, IngressRoute and
      middleware.
- [x] 4.2 Run `helmfile -l name=datahub-local-core-automation-opencode template`
      in `releases/automation` and inspect the `OPENCODE_CONFIG_CONTENT` value and
      the egress rule.
- [x] 4.3 Run `openspec validate --all` in this repository.

## 5. Cluster verification

- [x] 5.1 Temporary apply of the rendered release on 2026-12-25: the Pod became
      2/2 Ready, the image volume resolved on `datahublocal-amd-1`, `/api/health`
      answered, and the sidecar `/healthz` answered. The temporary resources were
      removed again; the GitOps deploy waits on merge.
- [ ] 5.2 Confirm the UI redirects through oauth2-proxy and loads after dex login
      without a Basic prompt. Verified so far: anonymous request redirects to dex,
      and direct pod access answers 401 without Basic and 200 with the injected
      credential.
- [x] 5.3 With the egress rule applied to a temporary patch, a standalone OpenCode
      server in the OpenCode pod listed `open-design` connected beside `fc`, `k8s`
      and `n8n`, and the MCP `list_projects` call returned the daemon's empty list.
      The egress patch was removed after the check.
- [ ] 5.4 Confirm a Velero filesystem backup takes the pre-hook snapshot and copies
      `data`. Verified so far: running the hook inside the Pod wrote
      `/data/backups/opendesign-backup-*.sqlite` and `pragma integrity_check`
      returned `ok`.
