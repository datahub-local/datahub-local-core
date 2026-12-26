# Spec Delta

## MODIFIED Requirements

### Requirement: Firecrawl is the self-hosted MCP bridge

The release SHALL NOT deploy a Firecrawl server or hold a Firecrawl account key.
The server's OpenCode configuration SHALL register the `fc` MCP server at
`http://{{ .Values.release_name }}-data-litellm.data.svc.cluster.local:4000/firecrawl/mcp`
with `oauth: false` and
`x-litellm-api-key: Bearer {env:LITELLM_API_KEY}`, and
`OPENCODE_FIRECRAWL_MCP_URL` SHALL name the same LiteLLM URL. LiteLLM SHALL
restrict the upstream to `firecrawl_scrape`, `firecrawl_search` and
`firecrawl_map`. The server SHALL NOT enable the native `websearch` or
`webfetch` tools.

#### Scenario: Search works through the bridge

- **WHEN** the agent searches
- **THEN** results arrive from the self-hosted Firecrawl API in `data`
- **AND** the server makes no direct web request

#### Scenario: No Firecrawl key exists

- **WHEN** the release is rendered and the cluster is searched
- **THEN** there is no Firecrawl Deployment and no `firecrawl-token` Secret
- **AND** `FIRECRAWL_API_KEY` is absent from every container

### Requirement: The agent reads cluster state through the Kubernetes MCP bridge

The server's OpenCode configuration SHALL register the remote MCP server `k8s`
at `http://{{ .Values.release_name }}-data-litellm.data.svc.cluster.local:4000/k8s/mcp`
with `oauth: false` and `x-litellm-api-key: Bearer {env:LITELLM_API_KEY}`;
`OPENCODE_K8S_MCP_URL` SHALL name the same LiteLLM URL. The server SHALL keep
no route to the Kubernetes API and no client credential; the LiteLLM gateway
and its read-only Kubernetes bridge are the only way it can see what it changed.
Its egress policy SHALL admit only DNS, LiteLLM on 4000, and the security egress
proxy on 3128.

#### Scenario: The agent inspects a workload

- **WHEN** the agent lists its Kubernetes tools
- **THEN** the `k8s_*` tools are present from the bridge
- **AND** a direct call to `kubernetes.default.svc` fails

### Requirement: Permissions name every needed directory and tool

The OpenCode config SHALL resolve every permission check without a silent `ask`, using the v2
ordered `permissions` ruleset:

- deny `webfetch` and `websearch`;
- deny reads of `*.env`, `*.env.*`, `*.pem`, `id_rsa*`, `id_ed25519*`, `.netrc` and `.kube/**`;
- deny the `bash` patterns `curl *`, `wget *`, `git push --force*` and `git push -f*`;
- deny `external_directory` for `*`, then allow `/workspace/*`, `/tmp/*`, and
  `/opt/data/.config/opencode/*`;
- allow `question`, so the agent can ask and the shim reports `needs_input`;
- allow `fc_firecrawl-firecrawl_scrape`, `fc_firecrawl-firecrawl_search`,
  `fc_firecrawl-firecrawl_map`, `k8s_*`, `n8n_*` and `open-design_*`; LiteLLM
  registers only the three Firecrawl tools for the `fc` server, so crawl, agent,
  monitor, interact, parse, and feedback never reach the permission layer.

The Firecrawl server SHALL set `codemode: false`, so its tools appear as native
`<server>_<tool>` actions rather than only through Code Mode. `read`, `edit`, `shell`, `glob` and
`grep` SHALL otherwise remain allowed inside the workspace.

#### Scenario: The directories the agent needs are reachable

- **WHEN** the agent writes under `/tmp`, reads its `AGENTS.md`, or runs `git`
- **THEN** the permission check allows it

#### Scenario: Only the registered bridge tools exist

- **WHEN** the agent lists its bridge tools
- **THEN** only `fc_firecrawl-firecrawl_scrape`, `fc_firecrawl-firecrawl_search`,
  `fc_firecrawl-firecrawl_map`, `k8s_*`, `n8n_*` and `open-design_*` are present

### Requirement: Egress is explicit per workload

- Server Pod: DNS, `data/litellm` on 4000, and the `security` egress proxy on
  3128. No Kubernetes API, no direct `automation` MCP Service or OpenDesign Pod,
  and no direct public HTTPS.
- Web proxy Pod: DNS and the server on 4096 only.
- Shim Pod: DNS and the server on 4096 only.

The server SHALL set `HTTP_PROXY` and `HTTPS_PROXY` to the proxy Service and `NO_PROXY` to the
cluster domains, so installs, GitHub calls and `helmfile` chart resolution work; a client that
ignores them is denied rather than leaking. The proxy's own allowlist is the `egress-proxy`
capability, and SHALL include the helm chart repositories these releases use, including the hosts
their redirects land on.

#### Scenario: The API server is unreachable

- **WHEN** the agent shells out to the Kubernetes API or another private address
- **THEN** the connection is denied by the policy and by the proxy's private ACL

#### Scenario: Public access is allowlisted

- **WHEN** the server resolves a public host and opens a socket
- **THEN** the policy permits only the proxy Pod on 3128
- **AND** the proxy allows only its `pypi`, `github`, `npm`, `helm`, `alpine` and `slack` domains

### Requirement: The shim is registered for Hermes and personas

The shim Service SHALL carry `app.kubernetes.io/name: mcpserver` and port 8080. The release SHALL
create one `sympozium.ai/v1alpha1 MCPServer` named for the shim, labelled
`sympozium.ai/catalog: "true"`, with `spec.url` at `/mcp` and `spec.transportType: http`. Hermes'
`config.mcp_servers.opencode` SHALL point at
`http://{{ .Values.release_name }}-data-litellm.data.svc.cluster.local:4000/opencode/mcp` with
the LiteLLM key header and `timeout: 900`.

#### Scenario: Hermes reaches the shim

- **WHEN** Hermes calls the `opencode` MCP server
- **THEN** the LiteLLM gateway admits and routes the call to the shim
- **AND** a 120-second bounded wait is not cut off by the MCP client timeout
