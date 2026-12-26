# Tasks

## 1. LiteLLM MCP server catalog

- [x] 1.1 Add all 15 active MCP server entries (`k8s`, `github`, `trino`,
      `firecrawl`, `n8n`, `postgres`, `argocd`, `grafana`, `slack`,
      `opendesign`, `opencode`, `homelab_facts`, `semantic`,
      `semantic_finance`, `utils`) under `proxy_config.mcp_servers` in
      `releases/data/values/litellm.yaml.gotmpl` with internal Service URLs on
      8080 `/mcp`, `transport: http`, explicit `auth_type`, and the timeouts in
      the design; do not add the stale `postgres-http` or Sympozium `default`
      Firecrawl duplicates.
- [x] 1.2 Add `N8N_MCP_TOKEN` to the LiteLLM `envVars` derived from
      `.StateValues.security_github_client_secret | sha256sum | trunc 32` and
      configure the `n8n` entry with `auth_type: bearer_token` and
      `auth_value: os.environ/N8N_MCP_TOKEN`; confirm the rendered ConfigMap
      carries no token value.
- [x] 1.3 Run `helmfile template` in `releases/data` and inspect the LiteLLM
      ConfigMap: top-level `mcp_servers` contains every alias and URL, the n8n
      auth points at the environment, and no unrelated values change.

## 2. NetworkPolicy access for LiteLLM

- [x] 2.1 In `releases/automation/values/opendesign.yaml.gotmpl`, add the
      `data` namespace `app.kubernetes.io/name: litellm` pod selector to the
      OpenDesign ingress rule on port 8080 alongside the OpenCode server pod.
- [x] 2.2 In `releases/automation/values/opencode.yaml.gotmpl`, add the same
      `data` namespace LiteLLM pod selector to the `opencode-mcp` `mcp-ingress`
      rule on port 8080 alongside the `automation` namespace selector.
- [x] 2.3 Run `helmfile template` in `releases/automation` and inspect both
      rendered NetworkPolicies: the LiteLLM selector is present and all other
      ingress/egress rules are unchanged.
- [x] 2.4 Run `openspec validate --all` and confirm the change and existing
      specs validate.

## 3. Windows-local client verification

- [ ] 3.1 From the Windows PC, confirm `https://data-litellm.<gateway_hostname>`
      resolves and presents a trusted certificate; fetch
      `/.well-known/oauth-protected-resource/mcp` and confirm the MCP URL in the
      response; confirm an unauthenticated `POST /mcp` returns `401` with
      `WWW-Authenticate` pointing at that metadata.
- [ ] 3.2 Configure OpenCode v2 on Windows with the remote MCP server
      `https://data-litellm.<gateway_hostname>/mcp` (OAuth enabled by default),
      run `opencode mcp auth` (or `/mcps`), complete the LiteLLM → Dex browser
      login and consent, and confirm `opencode mcp list` shows connected with
      tools from multiple servers; verify tokens live outside the project
      config.
- [ ] 3.3 Verify one tool call per published server through LiteLLM (or
      `GET /v1/mcp/server` plus a representative tool call per alias): n8n
      succeeds with the injected bearer, OpenDesign and OpenCode succeed through
      the updated NetworkPolicies, and no request leaks the LiteLLM admission
      header upstream.
- [ ] 3.4 Verify a second OAuth-capable MCP client (or MCP Inspector) completes
      the same discovery/DCR login, and a header-capable client succeeds with
      `oauth: false` plus `x-litellm-api-key: Bearer <virtual key>`.

## 4. Cluster rollout verification

- [ ] 4.1 After the GitOps deployment, confirm the LiteLLM pod is ready and
      `GET /v1/mcp/server` lists all 15 aliases with the expected URLs.
- [ ] 4.2 Confirm from an outside Pod that the MCP Services still have no
      Traefik IngressRoute and the only published MCP origin is the existing
      `data-litellm` route (without oauth2-proxy).
- [ ] 4.3 Confirm the OpenDesign and opencode-mcp ingress NetworkPolicies allow
      the LiteLLM pod and deny an unrelated Pod on 8080.
