# Tasks

## 1. Configuration

- [x] 1.1 Extend the `seed-config` init container in
      `releases/automation/values/opendesign.yaml.gotmpl` to create/merge
      `/data/media-config.json` with the `custom-image` provider base URL and
      model `openrouter/google/gemini-3.1-flash-image`.
- [x] 1.2 Add `OD_CUSTOM_IMAGE_API_KEY` to the `main` container from
      `litellm-auth-credentials` key `API_KEY`.

## 2. Verification

- [x] 2.1 `helmfile -l name=datahub-local-core-automation-opendesign template`
      renders the seeded media config and secret environment variable.
- [x] 2.2 Live rollout completed 2/2 Ready; `/data/media-config.json` contains
      the LiteLLM base URL and model, while `/data/app-config.json` still has the
      OpenCode LiteLLM DeepSeek selection.
- [x] 2.3 `GET /api/media/config` reports `custom-image` as configured with
      `source: env`, the LiteLLM base URL and the Gemini image model.
- [x] 2.4 A live `od media generate --surface image --model custom-image` run
      through the daemon produced a 514KB JPEG through LiteLLM with
      `providerId: custom-image`, `providerNote` naming
      `openrouter/google/gemini-3.1-flash-image`, and no stub fallback.
- [x] 2.5 `openspec validate --all` passes in this repository.
- [ ] 2.6 [UNVERIFIED] The browser Settings → Media providers screen displays
      Custom Image API as configured with the seeded Base URL and Model. Server-
      side API and generation are verified; browser rendering needs the owner's
      check.
