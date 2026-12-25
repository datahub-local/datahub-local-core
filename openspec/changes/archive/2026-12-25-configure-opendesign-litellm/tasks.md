# Tasks

## 1. Release configuration

- [x] 1.1 Add `ghcr.io/anomalyco/opencode: 1.19.6` to `values/_version.yaml`.
- [x] 1.2 Add `releases/automation/files/opendesign/opencode.json` and render it as
      the `opencode-config` ConfigMap.
- [x] 1.3 Mount the OpenCode image volume at `/opt/opencode-cli` and the config at
      `/opt/opencode-config` on `main`; set `OPENCODE_BIN`, `OPENCODE_CONFIG`,
      `LITELLM_BASE_URL`, `LITELLM_API_KEY` and `HOME=/data/opencode-home`.
- [x] 1.4 Add the restricted `seed-config` init container that fills default
      onboarding/agent/model/reasoning fields in `/data/app-config.json` without
      overwriting existing choices.
- [x] 1.5 Add the LiteLLM pod egress rule (namespace `data`, port 4000) to the
      OpenDesign egress NetworkPolicy.

## 2. Verification

- [x] 2.1 `helmfile -l name=datahub-local-core-automation-opendesign template`
      in `releases/automation` renders the init container, image/config volumes,
      environment and egress rule.
- [x] 2.2 Live apply: the pod rolled out 2/2 Ready; `/data/app-config.json`
      contains `onboardingCompleted: true`, `agentId: "opencode"` and
      `agentModels.opencode` with the LiteLLM model and `max` reasoning.
- [x] 2.3 Live `/api/agents` reports `opencode` available as `1.19.6`, models
      source `live`, model `litellm/deepseek-v4.1-flash` with reasoning options
      including `max`.
- [x] 2.4 A direct `opencode run --variant max` and a daemon `POST /api/runs`
      both completed against LiteLLM `deepseek-v4.1-flash`.
- [x] 2.5 `openspec validate --all` passes in this repository.
- [ ] 2.6 [UNVERIFIED] The signed-in browser opens OpenDesign directly on the
      workspace with OpenCode + `litellm/deepseek-v4.1-flash` selected, with no
      onboarding prompt. Verified server-side via `/api/app-config`, `/api/agents`
      and a daemon run; browser rendering still needs the owner's check.
