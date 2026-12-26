# Design

## Context

OpenDesign's media dispatcher reads provider credentials from
`<OD_DATA_DIR>/media-config.json` and overlays API keys from environment
variables (`OD_CUSTOM_IMAGE_API_KEY` for the `custom-image` provider). Base URL
and model are not environment-configurable, so they must be seeded into the JSON
file on the `/data` volume. The daemon validates media generation requests
against configured providers and writes generated files into the project.

LiteLLM's `releases/data/values/litellm.yaml.gotmpl` already declares four
OpenRouter image-generation models with `model_info.mode: image_generation`.
Verified directly through the in-cluster Service against
`/v1/images/generations`:

- `openrouter/openai/gpt-image-2.5-sunburst`
- `openrouter/google/gemini-3.1-flash-image`
- `openrouter/qwen/qwen-image-3-pro`
- `openrouter/bytedance-seed/seedream-5-0-pro`

`gemini-3.1-flash-image` was the fastest (about 6s for 1024×1024) and returned a
complete base64 image.

## Decisions

### 1 — seed `media-config.json` without storing the API key

`seed-config` writes the minimal provider entry:

```json
{
  "providers": {
    "custom-image": {
      "baseUrl": "http://<release>-data-litellm.data.svc.cluster.local:4000/v1",
      "model": "openrouter/google/gemini-3.1-flash-image"
    }
  }
}
```

It preserves existing `providers` entries, existing `custom-image` fields and
`aliases`, filling only missing `baseUrl`/`model`. The API key comes from
`OD_CUSTOM_IMAGE_API_KEY` via `secretKeyRef` to `litellm-auth-credentials`
(`API_KEY`), so `/api/media/config` reports `source: env` and no secret lands on
the PVC.

### 2 — use the existing LiteLLM image model

No new model entry is needed in LiteLLM: the four existing OpenRouter image
models are already registered under their `openrouter/...` names and work.
OpenDesign's `custom-image` provider accepts any OpenAI-compatible model id, and
its renderer passes `credentials.model` as the wire model to
`/v1/images/generations`. If a different image model is preferred, change the
seeded `model` value; the other three are ready to use without a LiteLLM change.
