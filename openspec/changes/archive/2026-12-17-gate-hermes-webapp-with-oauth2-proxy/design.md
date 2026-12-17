# Design

## Context

Hermes fails closed when the Webapp is reachable beyond loopback: a non-loopback bind or a
non-loopback `webapp.public_url` refuses to start without a registered sign-in provider. The
bundled providers are `nous`, `basic`, `self-hosted`, and the non-interactive `session-token`
provider, which activates from `HERMES_DASHBOARD_SESSION_TOKEN` and serves nothing on `/login`.

The gateway runs `nousresearch/hermes-agent:v1.0.1`. Its auth middleware reads the deployment
session token from `X-Hermes-Session-Token` (and `/api/ws?token=` on WebSocket) and accepts it on
its own only when no browser login could hold it; `session-token` is one of those credentials.
In gated mode the browser SPA mints a one-use `/api/auth/ws-ticket` over REST, so the header
injected on every REST request is enough for its WebSocket too.

## Decisions

### 1 — oauth2-proxy is the only browser sign-in

The IngressRoute keeps `security/oauth2-proxy-auth` on the catch-all Host rule and routes
`/oauth2/` to the `oauth2-proxy` Service in `security`. The Webapp's own Dex client is removed;
there is no `/auth/callback`, no PKCE cookie and no native login state to expire into a 400.

### 2 — Traefik injects the deployment session token

The Webapp still refuses an unauthenticated non-loopback bind, so the bundled `session-token`
provider is provisioned instead of disabling the gate. A Traefik `headers` middleware on the
gated route injects `X-Hermes-Session-Token`, derived as
`sha256(security_github_client_secret)[:32]` the same way as the n8n and OpenCode tokens. Only
requests oauth2-proxy admitted receive it; a direct pod request gets a 401. The same middleware
sets `Cookie` to the empty string (Traefik removes an empty `customRequestHeaders` value) so a
Hermes OIDC cookie left from before the deploy cannot shadow the injected session token; the
Webapp needs no cookies with the session-token provider. Task 3.4 confirms the header reaches
Hermes without the stale cookie on a live request.

### 3 — Hermes Desktop presents its own session token

The native app connects with the same token in the `X-Hermes-Session-Token` header on REST and
`?token=` on `/api/ws`. It has no oauth2-proxy browser cookie, so a higher-priority route matching
either credential goes straight to Hermes, which verifies the token itself. A browser never sends
those shapes (Traefik adds the header after routing and the SPA uses `?ticket=`), so it still
takes the oauth2-proxy route. The bypass rule outranks `/oauth2/` too; a request carrying that
header to `/oauth2/*` lands on Hermes, which rejects an invalid token.

### 4 — Dex egress leaves the Pod

The removed `self_hosted` provider was the only reason the Pod reached the dex issuer on
`192.168.31.0/24:443`; oauth2-proxy in `security` reaches dex, not Hermes. The egress patch drops
the rule and the spec requirement follows.

## Risks

- The owner must update the oauth2-proxy Dex client in the bootstrap repository to allow the
  `automation-hermes` callback before the login completes.
- Existing browser tabs with Hermes OIDC cookies will be unauthenticated after deploy and are
  expected to reload through oauth2-proxy once; they clear on their own or on reload.
- Desktop must use the Session token connection mode with the derived token; the old self-hosted
  OAuth sign-in is intentionally gone.
