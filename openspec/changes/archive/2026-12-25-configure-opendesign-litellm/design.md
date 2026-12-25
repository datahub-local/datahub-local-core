# Design

## Context

OpenDesign `0.27.4` runs its daemon (`main`) and MCP bridge sidecar (`mcp`) from
`ghcr.io/nexu-io/od`, with daemon state on the `/data` volume. Verified against
the deployed pod and the `0.27.4` source:

- OpenDesign detects the local agent from `OPENCODE_BIN` and invokes
  `opencode models --verbose` for model metadata, then
  `opencode run --format json --dangerously-skip-permissions --dir <cwd>`
  with `--model` and `--variant <reasoning>`.
- The CLI's `OPENCODE_CONFIG` file is merged beneath OpenDesign's injected
  `OPENCODE_CONFIG_CONTENT` (permissions and MCP), and the spawned child inherits
  the daemon environment except OpenCode session controls.
- The daemon keeps `agentId`, `onboardingCompleted`, `designSystemId` and
  `agentModels` in `/data/app-config.json`; the browser merges that server config
  into its local state, so seeding the file is enough to skip onboarding and
  select the model.
- `ghcr.io/anomalyco/opencode:1.19.6` supports the v1 CLI flags and run event
  stream; `2.5.1`/`2.6.7` reject `--verbose` and `--dir`.

## Decisions

### 1 — a second OpenCode image volume for the v1 CLI

OpenDesign's Local AI runtime is pinned to OpenCode v1 by its command line, while
the shared OpenCode adapter image in `values/_version.yaml` is v2 (server API).
The OpenDesign pod therefore mounts `ghcr.io/anomalyco/opencode:1.19.6` as a
read-only image volume at `/opt/opencode-cli` only in `main`, with
`OPENCODE_BIN=/opt/opencode-cli/usr/local/bin/opencode`. `HOME` moves from the
read-only image default to `/data/opencode-home` on the backed-up volume so the
CLI can write sessions and logs.

### 2 — declarative LiteLLM provider, offline within the network policy

`releases/automation/files/opendesign/opencode.json` declares a single custom
provider `litellm` using `@ai-sdk/openai-compatible`, reading `baseURL` from
`LITELLM_BASE_URL` and the key from `LITELLM_API_KEY`, with the default model
`litellm/deepseek-v4.1-flash`. The model block declares `tool_call`, `reasoning`,
image input, 500000-token context and 131072-token output so
`opencode models --verbose` exposes the `low`/`medium`/`high`/`max` variants.
`autoupdate: false`, `OPENCODE_DISABLE_MODELS_FETCH=true` and
`OPENCODE_DISABLE_AUTOUPDATE=true` stop outbound catalog/update calls; the
NetworkPolicy admits only DNS and the `data` LiteLLM pod on port 4000.

OpenDesign injects an import-free event plugin file via
`OPENCODE_CONFIG_CONTENT`, and OpenCode 1.19.6 still attempts an npm setup for
plugin dependencies, logging a non-fatal `background dependency install failed`
warning without public egress. The run proceeds and tool events work; opening
public npm egress to silence the warning was rejected.

### 3 — seed `/data/app-config.json` once and preserve later choices

A `seed-config` init container using the same `ghcr.io/nexu-io/od` image runs
`node` with `/data` and `/tmp` mounted and the pod's restricted security context.
It fills only missing fields:

- `onboardingCompleted: true` when undefined
- `agentId: "opencode"` when null/undefined
- `agentModels.opencode.model: "litellm/deepseek-v4.1-flash"` and
  `agentModels.opencode.reasoning: "max"` when unset
- `designSystemId: "default"` when undefined

It writes atomically via a temporary file and creates `/data/opencode-home`.
Existing values are never overwritten, so a user selecting another model or
design system in the UI survives pod restarts and upgrades.

### 4 — memory headroom for the extra CLI process

The `main` container limit rises from `1Gi` to `2Gi`: the daemon now also hosts
the Node-based OpenCode CLI and its tool subprocesses on the same pod.
