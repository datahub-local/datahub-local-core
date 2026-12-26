# Spec Delta

## MODIFIED Requirements

### Requirement: Egress is DNS, LiteLLM, MCP, the egress proxy, and dex

The chart's NetworkPolicy SHALL stay enabled and its `/spec/egress` list SHALL be replaced by a
`jsonPatch` in `releases/automation/values/_kustomize.yaml.gotmpl`, because the chart template always
emits either `0.0.0.0/0` except RFC1918 or an allow-all and has no "no internet" switch; a strategic
merge would keep the public rule, so the patch replaces the list.

Egress SHALL allow DNS to `kube-system`'s kube-dns, LiteLLM on 4000, the `security` egress proxy on
3128, and `192.168.31.0/24` on 443. That last rule is dex: the Webapp's OIDC issuer is published
through Traefik, which runs hostNetwork, so the issuer hostname resolves to an RFC1918 node address
that no Service selector can match. No direct `app.kubernetes.io/name: mcpserver` rule SHALL exist;
LiteLLM is the sole MCP entry point. No rule SHALL allow a general public address. Ingress SHALL
stay limited to the Webapp listener on 9120 from Traefik's node network and the pod CIDR.

The gateway SHALL set `HTTP_PROXY` and `HTTPS_PROXY` to the proxy Service and `NO_PROXY` to the
cluster and gateway-host suffix, so LiteLLM, the API server and dex bypass the proxy while Slack,
GitHub and PyPI go through it.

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

### Requirement: MCP tools are the namespace's own Sympozium servers

`config.mcp_servers` SHALL register the MCP servers through LiteLLM at
`http://{{ .Values.release_name }}-data-litellm.data.svc.cluster.local:4000/<alias>/mcp`, each with
`headers: {x-litellm-api-key: "Bearer ${env:OPENAI_API_KEY}"}`, so LiteLLM is the single MCP entry
point and no upstream MCP credential reaches the gateway ConfigMap. The server entries are `k8s`,
`argocd`, `github`, `grafana`, `postgres`, `trino`, `slack`, `firecrawl`, `opencode` and `n8n`;
their upstream implementations remain the namespace's shared `…-mcp-*` Services, the dedicated
`…-mcp-firecrawl-http` Service (self-hosted Firecrawl API in `data`), the `…-mcp-github` proxy
(minting the manager App token per request), and the `opencode` shim. The `firecrawl` entry SHALL
keep only `firecrawl-firecrawl_scrape`, `firecrawl-firecrawl_search` and `firecrawl-firecrawl_map`
in its `tools.include`, matching LiteLLM's `<alias>-<tool>` naming and LiteLLM's three-tool
`allowed_tools`; its `github` tools SHALL exclude `create_repository`, `fork_repository`,
`delete_repository`, `delete_file` and `merge_pull_request`. The gateway SHALL disable the native
`web` and `browser` toolsets on every platform through `config.agent.disabled_toolsets`, so those
tools are not offered on Slack, CLI, dashboard or cron surfaces. Slack SHALL be reached through
the egress proxy, whose allowlist carries `.slack.com`; there SHALL be no direct public rule for it.

#### Scenario: The agent discovers the namespace's tools

- **WHEN** the gateway enumerates MCP tools
- **THEN** every registered LiteLLM endpoint completes the MCP handshake and reports its tools

#### Scenario: github uses its own transport

- **WHEN** the gateway connects to `github`
- **THEN** LiteLLM routes the call to the dedicated HTTP instance rather than the shared stdio bridge
- **AND** the request carries the token from the Pod environment

#### Scenario: Firecrawl is reachable through the bridge

- **WHEN** the gateway connects to `firecrawl`
- **THEN** LiteLLM routes the call to the bridge in its own namespace on 8080
- **AND** a scrape returns page markdown from the self-hosted API in `data`

#### Scenario: Firecrawl replaces the native web tools

- **WHEN** the gateway's tool list is read for any platform
- **THEN** `web` and `browser` are absent
- **AND** only the three included Firecrawl tools are registered from `firecrawl`
- **AND** Slack still receives events, through the egress proxy

#### Scenario: MCP is the only in-namespace egress besides LiteLLM

- **WHEN** the agent connects to any other Service in this namespace
- **THEN** the NetworkPolicy denies it
