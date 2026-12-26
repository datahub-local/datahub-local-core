# Spec Delta

## MODIFIED Requirements

### Requirement: Network access is least-privilege

`automation` SHALL select the OpenDesign Pod with native NetworkPolicies: ingress
to 7456 from `10.42.0.0/16` and `192.168.31.0/24`, ingress to 8080 only from the
`data` namespace Pod labeled `app.kubernetes.io/name: litellm`, and egress only
DNS to `kube-system/kube-dns` plus TCP 4000 to the `data` namespace Pod labeled
`app.kubernetes.io/name: litellm`. The OpenCode `server` Pod SHALL NOT have
direct ingress to the MCP sidecar or direct egress to the OpenDesign Pod.

#### Scenario: Only Traefik and OpenCode reach the pod

- **WHEN** a Pod outside the Traefik or LiteLLM selectors connects to 7456 or 8080
- **THEN** the NetworkPolicy denies it

#### Scenario: OpenCode reaches the MCP sidecar

- **WHEN** the OpenCode `server` Pod calls the OpenDesign MCP server through
  LiteLLM
- **THEN** the LiteLLM gateway reaches the sidecar and returns its tools
- **AND** OpenCode has no direct egress to the OpenDesign Pod

#### Scenario: LiteLLM reaches the MCP sidecar

- **WHEN** the `data` namespace LiteLLM Pod connects to the OpenDesign Service
  on 8080
- **THEN** the ingress policy admits the call
- **AND** the MCP handshake succeeds

#### Scenario: The OpenCode CLI reaches LiteLLM

- **WHEN** the OpenDesign Pod connects to the LiteLLM pod in `data` on port 4000
- **THEN** the egress policy admits the call
- **AND** connections to any other external destination are denied

### Requirement: OpenDesign is registered as an MCP server in OpenCode

The OpenCode `server` Deployment SHALL set `OPENCODE_CONFIG_CONTENT` to a JSON
document registering the remote MCP server `open-design` at
`http://{{ .Values.release_name }}-data-litellm.data.svc.cluster.local:4000/opendesign/mcp`
with `oauth: false`, `x-litellm-api-key: Bearer {env:LITELLM_API_KEY}`, and
startup/catalog/execution timeouts 30s/60s/300s, plus an allow permission rule
for `open-design_*`. The deployment SHALL NOT bake the server into the adapter
image or rebuild it. The existing Firecrawl, Kubernetes and n8n servers SHALL
also point at LiteLLM per-server paths and remain in effect.

#### Scenario: OpenCode sees the server without losing the others

- **WHEN** the rendered OpenCode configuration is loaded by OpenCode v2
- **THEN** `mcp.servers` contains `open-design`, `fc`, `k8s` and `n8n`
- **AND** the `open-design` permission rule allows its tools

#### Scenario: Tools carry the server name

- **WHEN** OpenCode exposes OpenDesign's tools to the model
- **THEN** their actions are named `open-design_opendesign-<tool>`
- **AND** a tool call reaches the OpenDesign daemon through LiteLLM and returns
  project data
