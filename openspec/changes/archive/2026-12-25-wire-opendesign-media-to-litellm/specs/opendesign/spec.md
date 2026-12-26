# Spec Delta

## ADDED Requirements

### Requirement: OpenDesign media generation uses a LiteLLM image model

The OpenDesign `seed-config` init container SHALL seed `/data/media-config.json`
with a `providers.custom-image` entry whose `baseUrl` is
`http://{{ .Values.release_name }}-data-litellm.data.svc.cluster.local:4000/v1`
and whose `model` is `openrouter/google/gemini-3.1-flash-image`, preserving any
existing provider entries, fields and aliases. The `main` container SHALL set
`OD_CUSTOM_IMAGE_API_KEY` from the `litellm-auth-credentials` Secret key
`API_KEY`. The key SHALL NOT be written to the volume. LiteLLM SHALL retain its
registered `image_generation` models so the provider's model resolves through
the gateway.

#### Scenario: Media provider reports configured from server state

- **WHEN** the daemon starts and `GET /api/media/config` is queried
- **THEN** `providers.custom-image` reports `configured: true` with source `env`
- **AND** it lists the LiteLLM `/v1` base URL and
  `openrouter/google/gemini-3.1-flash-image`

#### Scenario: Image generation goes through LiteLLM

- **WHEN** a project runs `media generate --surface image --model custom-image`
- **THEN** the daemon calls LiteLLM's `/v1/images/generations` with the
  configured model and returns real image bytes
- **AND** `providerId` is `custom-image` with no stub fallback
