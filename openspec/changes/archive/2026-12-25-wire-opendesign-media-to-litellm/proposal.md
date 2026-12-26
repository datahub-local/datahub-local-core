# Proposal

## Why

The OpenDesign Settings → Media providers screen showed Custom Image API as
unconfigured, so design image generation could not use LiteLLM's image models.
LiteLLM already serves four OpenRouter image-generation models, all of which were
verified against `/v1/images/generations`, but OpenDesign has no daemon-side UI
path for LiteLLM and its browser provider form is local-only.

## What Changes

- Extend the OpenDesign `seed-config` init container to seed
  `/data/media-config.json` with the `custom-image` provider pointing at the
  in-cluster LiteLLM `/v1` base URL and the LiteLLM image model
  `openrouter/google/gemini-3.1-flash-image`, preserving any existing provider
  entries and aliases.
- Pass `OD_CUSTOM_IMAGE_API_KEY` to the daemon from the existing
  `litellm-auth-credentials` Secret key `API_KEY` so the daemon's media
  dispatcher authenticates to LiteLLM without storing the key in the volume.
