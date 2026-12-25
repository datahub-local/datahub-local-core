# Spec Delta

## ADDED Requirements

### Requirement: OpenDesign uses LiteLLM DeepSeek Flash through a local OpenCode CLI

The OpenDesign `main` container SHALL run OpenDesign's Local AI agent with the
upstream OpenCode v1 CLI image `ghcr.io/anomalyco/opencode` pinned by tag in
`values/_version.yaml`, mounted read-only as an image volume at
`/opt/opencode-cli`, with `OPENCODE_BIN=/opt/opencode-cli/usr/local/bin/opencode`.
OpenDesign `0.27.4` requires v1 CLI flags, so the release SHALL NOT reuse the v2
OpenCode adapter image for this runtime.

The release SHALL render an `opencode-config` ConfigMap from
`releases/automation/files/opendesign/opencode.json` and mount it at
`/opt/opencode-config`, with `OPENCODE_CONFIG=/opt/opencode-config/opencode.json`.
The configuration SHALL declare one provider `litellm` using
`@ai-sdk/openai-compatible`, base URL `{env:LITELLM_BASE_URL}` and API key
`{env:LITELLM_API_KEY}`, the model `deepseek-v4.1-flash` with tool calling,
reasoning and image input, 500000-token context and 131072-token output limits,
and default model `litellm/deepseek-v4.1-flash`. The container SHALL get
`LITELLM_BASE_URL` pointing at
`http://{{ .Values.release_name }}-data-litellm.data.svc.cluster.local:4000/v1`,
`LITELLM_API_KEY` from the `litellm-auth-credentials` Secret key `API_KEY`,
`OPENCODE_DISABLE_MODELS_FETCH=true`, `OPENCODE_DISABLE_AUTOUPDATE=true` and a
writable `HOME=/data/opencode-home`.

A restricted `seed-config` init container using the pinned OpenDesign image SHALL
mount `/data` and `/tmp` and fill missing values in `/data/app-config.json`:
`onboardingCompleted: true`, `agentId: "opencode"`,
`agentModels.opencode.model: "litellm/deepseek-v4.1-flash"`,
`agentModels.opencode.reasoning: "max"`, and `designSystemId: "default"`. It
SHALL NOT overwrite values already present on the volume and SHALL create
`/data/opencode-home`. The `main` container memory limit SHALL be at least `2Gi`.

#### Scenario: OpenCode detects the LiteLLM model

- **WHEN** the pod is running and `/api/agents` is queried
- **THEN** the `opencode` agent is available with a live model list
- **AND** `litellm/deepseek-v4.1-flash` is listed with reasoning options
  including `max`

#### Scenario: First start skips onboarding with the LiteLLM selection

- **WHEN** the pod starts with an empty `/data` volume
- **THEN** `/data/app-config.json` has `onboardingCompleted: true`,
  `agentId: "opencode"` and the LiteLLM model with `reasoning: "max"`
- **AND** `/data/opencode-home` exists and is owned by the daemon user

#### Scenario: The model runs through LiteLLM

- **WHEN** a design run selects `opencode` with
  `litellm/deepseek-v4.1-flash` and `reasoning: "max"`
- **THEN** OpenCode spawns with the configured provider and completes through
  the in-cluster LiteLLM gateway

## MODIFIED Requirements

### Requirement: Network access is least-privilege

`automation` SHALL select the OpenDesign Pod with native NetworkPolicies: ingress
to 7456 from `10.42.0.0/16` and `192.168.31.0/24`, ingress to 8080 only from the
OpenCode `server` Pod, and egress only DNS to `kube-system/kube-dns` plus TCP
4000 to the `data` namespace Pod labeled `app.kubernetes.io/name: litellm`. The
OpenCode `server` egress policy SHALL admit the OpenDesign Pod on 8080.

#### Scenario: Only Traefik and OpenCode reach the pod

- **WHEN** a Pod outside those selectors connects to 7456 or 8080
- **THEN** the NetworkPolicy denies it

#### Scenario: OpenCode reaches the MCP sidecar

- **WHEN** the OpenCode `server` Pod connects to the OpenDesign Service on 8080
- **THEN** the egress and ingress policies both admit the call

#### Scenario: The OpenCode CLI reaches LiteLLM

- **WHEN** the OpenDesign Pod connects to the LiteLLM pod in `data` on port 4000
- **THEN** the egress policy admits the call
- **AND** connections to any other external destination are denied
