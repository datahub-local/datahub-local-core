# Spec Delta

## MODIFIED Requirements

### Requirement: Network access is least-privilege

`automation` SHALL select the OpenDesign Pod with native NetworkPolicies: ingress
to 7456 from `10.42.0.0/16` and `192.168.31.0/24`, ingress to 8080 only from the
OpenCode `server` Pod and the `data` namespace Pod labeled
`app.kubernetes.io/name: litellm`, and egress only DNS to
`kube-system/kube-dns` plus TCP 4000 to the `data` namespace Pod labeled
`app.kubernetes.io/name: litellm`. The OpenCode `server` egress policy SHALL admit
the OpenDesign Pod on 8080.

#### Scenario: Only Traefik and OpenCode reach the pod

- **WHEN** a Pod outside the Traefik, OpenCode or LiteLLM selectors connects to
  7456 or 8080
- **THEN** the NetworkPolicy denies it

#### Scenario: OpenCode reaches the MCP sidecar

- **WHEN** the OpenCode `server` Pod connects to the OpenDesign Service on 8080
- **THEN** the egress and ingress policies both admit the call

#### Scenario: LiteLLM reaches the MCP sidecar

- **WHEN** the `data` namespace LiteLLM Pod connects to the OpenDesign Service
  on 8080
- **THEN** the ingress policy admits the call
- **AND** the MCP handshake succeeds

#### Scenario: The OpenCode CLI reaches LiteLLM

- **WHEN** the OpenDesign Pod connects to the LiteLLM pod in `data` on port 4000
- **THEN** the egress policy admits the call
- **AND** connections to any other external destination are denied
