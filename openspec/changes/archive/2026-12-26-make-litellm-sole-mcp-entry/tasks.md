# Tasks

## 1. n8n MCP stdio bridge

- [x] 1.1 In `releases/automation/values/mcp.yaml.gotmpl`, replace the n8n-mcp
      HTTP container with `supercorp/supergateway` running
      `node /n8n-mcp/app/dist/mcp/stdio-wrapper.js` with
      `--outputTransport streamableHttp --stateful --port 8080 --healthEndpoint /healthz`,
      uid/gid 1000, read-only root filesystem, and `/tmp` emptyDir.
- [x] 1.2 Mount the pinned n8n-mcp OCI image at `/n8n-mcp` and keep
      `NODE_ENV`, `WEBHOOK_SECURITY_MODE=permissive`, `N8N_API_URL`,
      `N8N_API_KEY` from `n8n-secrets`, `DISABLED_TOOLS` and `HOME=/tmp`;
      remove `AUTH_TOKEN`, `MCP_MODE=http`, `HOST` and `PORT`; probe `/healthz`;
      raise memory limit to 2Gi.
- [x] 1.3 Add the n8n ingress NetworkPolicy allowing port 8080 only from the
      `data` namespace LiteLLM Pod.

## 2. LiteLLM sole entry point for OpenCode and Hermes

- [x] 2.1 In `releases/data/values/litellm.yaml.gotmpl`, set every
      `mcp_servers` entry to `auth_type: none` and `allow_all_keys: true`,
      restrict `firecrawl` to its three tools with `allowed_tools`, and remove
      `N8N_MCP_TOKEN` from `envVars`.
- [x] 2.2 In `releases/automation/values/opencode.yaml.gotmpl`, point `fc`,
      `k8s`, `n8n` and `open-design` at LiteLLM per-server URLs with
      `x-litellm-api-key: Bearer {env:LITELLM_API_KEY}`, add the prefixed
      Firecrawl permission actions, remove `OPENCODE_N8N_MCP_TOKEN`, and drop
      direct MCP/OpenDesign egress.
- [x] 2.3 In `releases/automation/values/hermes.yaml.gotmpl`, point all ten MCP
      servers at LiteLLM per-server URLs with
      `x-litellm-api-key: Bearer ${env:OPENAI_API_KEY}`, update the Firecrawl
      include names, and remove the n8n header and `N8N_MCP_AUTH_TOKEN`.
- [x] 2.4 In `releases/automation/values/_kustomize.yaml.gotmpl`, remove the
      direct `app.kubernetes.io/name: mcpserver` egress rule from Hermes.
- [x] 2.5 In `releases/automation/values/opendesign.yaml.gotmpl`, admit only
      the `data` namespace LiteLLM Pod on port 8080.

## 3. Render and validate

- [x] 3.1 Render `mcp`, `litellm`, `opencode` and `opendesign` releases and
      inspect the n8n Deployment, NetworkPolicy, LiteLLM `mcp_servers`,
      OpenCode config JSON and MCP URLs; confirm no n8n MCP bearer token remains.
- [ ] 3.2 Render `hermes` (the local helm client currently fails on the GHCR
      chart pull because the host credential helper cannot load libsecret; the
      values change is limited to the MCP block and env removal).
- [x] 3.3 Verify a temporary pod running the new supergateway/n8n-mcp stdio
      configuration answers `initialize` and lists n8n tools.
- [x] 3.4 Run `openspec validate --all`.

## 4. Live verification

- [ ] 4.1 After deployment, verify `GET /v1/mcp/server` lists all 15 servers and
      `/firecrawl/mcp`, `/k8s/mcp`, `/n8n/mcp` list their tools with the
      read-only key.
- [ ] 4.2 Verify OpenCode and Hermes reach MCP tools through LiteLLM and that
      direct Pod-to-MCP egress is denied by their NetworkPolicies.
- [ ] 4.3 Verify LiteLLM reaches n8n and OpenDesign on 8080 and unrelated Pods
      are denied.
