# Proposal

## Why

After `2026-12-25-add-opendesign` deployed OpenDesign, the UI opened on its
welcome/onboarding state with no AI configured. The `ghcr.io/nexu-io/od` image
ships no agent CLI, the daemon's `/data/app-config.json` had `agentId: null`, and
its egress NetworkPolicy allowed only DNS. OpenDesign's Local AI mode expects an
OpenCode CLI on `PATH` and a server-side agent/model selection.

## What Changes

- Mount the upstream OpenCode v1 CLI image (`ghcr.io/anomalyco/opencode`, pinned
  in `values/_version.yaml`) read-only at `/opt/opencode-cli` and point
  `OPENCODE_BIN` at it. OpenDesign `0.27.4` spawns v1 flags (`models --verbose`,
  `run --dir`) that the existing OpenCode v2 image no longer accepts.
- Add an `opencode.json` ConfigMap defining the in-cluster LiteLLM provider via
  `@ai-sdk/openai-compatible`, the `deepseek-v4.1-flash` model, and the
  `litellm/deepseek-v4.1-flash` default. Mount it at `/opt/opencode-config`,
  pass `LITELLM_BASE_URL` and `LITELLM_API_KEY` from the existing
  `litellm-auth-credentials` Secret, and give the CLI a writable
  `/data/opencode-home` as `HOME`.
- Seed `/data/app-config.json` from a restricted `seed-config` init container so
  onboarding is completed, the local `opencode` agent is selected with
  `litellm/deepseek-v4.1-flash` and `reasoning: max`, and any later user choices
  are preserved.
- Add an egress NetworkPolicy rule allowing the OpenDesign pod to reach the
  `data` namespace LiteLLM pod on port 4000.
