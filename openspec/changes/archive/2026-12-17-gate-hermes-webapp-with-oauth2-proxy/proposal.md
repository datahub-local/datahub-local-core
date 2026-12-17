# Proposal

## Why

The Hermes Webapp gates itself with its own Dex OIDC client `hermes`
(`dashboard.oauth.self_hosted`). A stale browser callback and an expired native login both end in
HTTP 400 (`Missing PKCE state cookie`, `OAuth state mismatch`, `Native login expired or unknown`),
and the owner asked to reach the agent through the same oauth2-proxy SSO gate every other service
uses.

## What Changes

- Put the `automation-hermes` IngressRoute behind `security/oauth2-proxy-auth` and route
  `/oauth2/` to the oauth2-proxy Service.
- Remove the Webapp's self-hosted Dex client and `HERMES_DASHBOARD_OIDC_CLIENT_SECRET`.
- Provision `HERMES_DASHBOARD_SESSION_TOKEN` for the bundled non-interactive session-token
  provider and inject the same derived token from a Traefik middleware after oauth2-proxy admits
  the browser, so the Webapp stays fail-closed without a second sign-in or an OAuth callback.
- Keep the Hermes Desktop session-token path out of ForwardAuth, since it presents the token
  itself (header on REST, `?token=` on WebSocket) and Hermes verifies it.
- Drop the Webapp's Dex egress rule, which no longer has a client in the Pod.

Not changed: the Webapp listener and port, the Service, the NetworkPolicy ingress rules, the
LiteLLM/MCP path, Slack, or every other release. The owner registers the oauth2-proxy Dex client in
the bootstrap repository outside this one.

## Capabilities

### Modified Capabilities

- `hermes-gateway`: the inbound Webapp is gated by oauth2-proxy with a session-token Webapp gate
  instead of its own Dex OIDC client, and egress no longer includes dex.

## Impact

- `releases/automation/templates/ingress_route.yaml`: Hermes routes and session-token middleware.
- `releases/automation/values/hermes.yaml.gotmpl`: session-token env, removed self-hosted OIDC.
- `releases/automation/values/_kustomize.yaml.gotmpl`: removed dex egress rule.
- `openspec/specs/hermes-gateway/spec.md`: updated by the delta on archive.
