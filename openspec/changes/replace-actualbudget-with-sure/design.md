# Design

## Context

Sure is a Rails application on Ruby 3.4 with Sidekiq, PostgreSQL and Redis. Verified
against `we-promise/sure` `main` and the `2026.11.30` image on 2026-12-04:

- The image is multi-arch. `ghcr.io/we-promise/sure:2026.11.30` publishes
  `linux/amd64` and `linux/arm64`; `stable` currently points at the same
  release. The tag drops the leading `v`.
- `bin/docker-entrypoint` runs `./bin/rails db:prepare` only when the command is
  `./bin/rails server`. Every other command, including `bundle exec sidekiq`,
  starts without migrating.
- The app answers `GET /up`; `/api/v1/version` needs an API key.
- Transactions are created with `POST /api/v1/transactions` and the header
  `X-Api-Key`. The request carries `external_id` and `source`, scoped to the
  account; a repeat of the same pair returns `200` with the existing row rather
  than creating a second one.
- There is no account-create endpoint. `GET /api/v1/accounts` lists accounts;
  creation is a UI step.
- Categories support a two-level hierarchy and `POST /api/v1/categories` only
  creates a subcategory under a parent. Rules are read-only through the API.
- OIDC is configured by `OIDC_ISSUER`, `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET`
  and `OIDC_REDIRECT_URI`, with the callback at
  `/auth/openid_connect/callback`. Local login is controlled by
  `AUTH_LOCAL_LOGIN_ENABLED` and `AUTH_LOCAL_ADMIN_OVERRIDE_ENABLED`;
  `ONBOARDING_STATE` controls whether a new family can be created.
- `SECRET_KEY_BASE` also seeds the Active Record encryption keys when
  `ACTIVE_RECORD_ENCRYPTION_*` is unset. Changing it after first boot makes
  already-encrypted data unreadable.

The cluster already runs CNPG PostgreSQL 18.1 (`data`) and Valkey 9.2.1
(`data`). `media-miniflux` already reaches the CNPG cluster cross-namespace, so
the network path and the credential sync are established; `other` has no
database consumer today. `other` uses `bjw-s-labs/app-template` for every one of
its own releases.

## Goals / Non-Goals

**Goals:**

- One Sure instance at `other-sure.<gateway_hostname>`, in place of Actual
  Budget, with durable application data.
- Exactly one writer to the budget: the finance pipeline.
- Login through the existing Dex only; the owner has no local password.
- A rollout that cannot deadlock on a `ReadWriteOnce` volume.

**Non-Goals:**

- Importing the Actual budget file.
- Running Sure's own bank sync, its AI features, or its mobile/desktop clients.
- A dedicated database or cache instance for Sure.
- SMTP, invitations, or self-service password reset.

## Decisions

### 1 — One pod, two containers, one `ReadWriteOnce` volume

`app-template` renders one controller with a `web` container and a `worker`
container. Both mount the same PVC at `/rails/storage` through `advancedMounts`,
which is what the upstream compose does with its shared `app-storage` volume. The
mount is deliberately not global: the bootstrap Job must not compete for the
`ReadWriteOnce` claim. The pod's strategy
is `Recreate`, because an RWO claim cannot be attached to two pods during a
rolling update — the same reason the actualbudget release uses `Recreate`.

Both containers run the same image. `web` keeps the image entrypoint and
command, so it migrates on boot. `worker` overrides the command with a shell
that polls `http://localhost:3000/up` and only then execs `bundle exec sidekiq`.
The two containers share the pod network, and the image installs `curl`, so the
gate costs no extra container.

The pod runs as UID/GID 1000 with `fsGroup: 1000`. The image's own user is 1000,
and an empty Longhorn claim arrives root-owned, so without the group the mount
is not writable; the upstream compose volume hides this because Docker seeds a
named volume from the image path.

*Alternatives considered.*

- **Two Deployments and a `ReadWriteMany` claim.** Longhorn's RWX mode needs the
  share-manager and an NFS client on every node; neither is used anywhere in the
  cluster today, so this trades a solved problem for an unverified dependency.
- **Two Deployments on the same RWO claim.** They schedule onto whichever node
  holds the volume, so one of the two can never start while the other runs.
- **A separate migration Job and two Deployments without the entrypoint.** The
  entrypoint re-runs `db:prepare` on every web start regardless, so the Job would
  add a second migration path without removing the first.
- **One container running both processes.** A Sidekiq crash would restart Rails,
  and the two log streams would interleave.

**Consequence:** a worker crash takes the web container down with it, because
they share a pod restart. Accepted: the worker is a queue consumer with no
state, and the web process restart is a few seconds.

### 2 — The platform database, not a bundled Postgres

Budget data is a source of truth for the owner, unlike Firecrawl's disposable
queue, so it belongs in the cluster that already has scheduled base backups and
WAL archiving. The cluster's `app` role owns databases created through
`postgres_extra_databases`; `sure` is added there and reached at
`{{ .Values.release_name }}-data-cloudnative-pg-cluster-18-rw.data.svc.cluster.local:5432`,
the same path Miniflux uses.

Adding a database does not restart the cluster: the CloudNativePG operator
creates it on reconciliation. Credentials come from
`postgresql-admin-credentials`, the same secret `media-miniflux` reads; its
`namespaces` list in the secrets repo gains `other`.

*Alternative considered:* a dedicated Postgres, as Firecrawl's `nuq-postgres`.
Rejected because the isolation it buys is not wanted here — the budget needs the
backups the shared cluster already takes, and a second instance would be another
stateful workload with no backup story of its own.

### 3 — The shared Valkey on its own logical database

Sure needs Redis for Sidekiq and the Rails cache. The shared Valkey is a
1.5Gi instance with 16 logical databases; 0 is LiteLLM and 1 is Firecrawl's
rate limiter, so Sure takes db 2. The URL is composed in the secrets repo from
the shared admin password, in the same shape as the existing valkey consumers.

*Alternative considered:* a dedicated Valkey release. Rejected: it adds a
workload and a PVC for data that is recoverable. Losing a queued Sidekiq job
delays that day's sync; the next scheduled run recreates the work, and the
transaction API is idempotent.

**Residual risk:** a `FLUSHALL` (rather than `FLUSHDB`) from another consumer
would drop Sure's queue too. Nothing in the cluster issues one; the alternative
is an extra instance for every app that wants a queue.

### 4 — Dex OIDC only, and a bootstrap Job that owns first boot

Sure registers a Dex static client `sure` with redirect
`https://other-sure.<gateway_hostname>/auth/openid_connect/callback`, and reuses
the shared Dex client secret the other clients use. That matches Actual's
position: SSO through the same provider, one client id per app.

First boot has no user to link an SSO identity to, and Sure's signup endpoint
refuses while `ONBOARDING_STATE=closed`. The instance therefore ships a PostSync
Job (`sure-bootstrap`) with three steps:

1. wait for the web Service's `/up`, so the schema exists;
2. run `bin/rails runner` on a script that, inside one transaction, takes
   `User.lock_first_user_role!` and creates the owner's family and user (as
   `super_admin` on an empty instance) with no local password, clearing one an
   earlier run left behind, then creates one `Depository` account per
   alias in `sure-credentials.accounts.json` (matched by name), every category in
   `sure-credentials.categories.json` (matched by name, with a palette colour and
   a suggested icon), and a `read_write` `ApiKey` named `finance-sync` (reused if
   active). It writes `base_url`, `api_key`, `accounts.json` and `categories.json`
   into a shared `emptyDir`;
3. a `kubectl` sidecar applies those four files as the `finance-sure` Secret in
   `data`.

The committed state is therefore closed and SSO-only from the first boot; there
is no window in which anyone can create a family, and the finance DAG needs no
manual secret fill.

The Role in `data` grants `get`/`update`/`patch` on `finance-sure` by name and
`create` on Secrets in `data`, because Kubernetes RBAC cannot scope `create` by
resource name. That create grant is the cost of the Job owning the Secret: a
compromised Sure image could create, but not read or update, another Secret in
`data`. The alternatives were an operator copying values by hand or a Secret in
Git that every sync would overwrite.

The owner has no local password. Sure's link form verifies one, so a passwordless
user could never link at first login; instead the Job creates the `OidcIdentity`
row itself, with `provider=openid_connect`, the Dex issuer, and the Dex subject.
Sure matches SSO logins on `(provider, uid)`, so the first login lands on the
family with no form at all.

That subject is not the raw Dex user id: v2.46 encodes it as
`base64url(proto3{user_id, conn_id})` in `server/tokens.GenSubject`. The Job
derives it from `sure-credentials.owner-dex-user-id` and
`sure-credentials.owner-dex-connector`, which name the identity Dex reports for
the owner when they sign in. Here that is the **GitHub** connector
(`connector_id=github user_id=734567` in Dex's login log), because that is the
credential the owner actually uses; the local static user is a different
subject. Dex logs the pair on every login, so it is observable rather than
guessed. If either value changes, or the owner signs in through a different
connector, the subject differs and the login falls back to the link page, which
cannot be completed without a password; the fix is to correct the pair from that
log line and re-run the Job.

`AUTH_JIT_MODE=link_only` and `ONBOARDING_STATE=closed` block both JIT and local
signup, so nobody can create a second family; `AUTH_LOCAL_LOGIN_ENABLED=false`
hides the password form, and the admin override is left at its default `false`
so no password path exists at all.
`RAILS_ASSUME_SSL=true` because Traefik terminates TLS, and
`APP_DOMAIN`/`ALLOWED_HOSTS` name the public host so Rails' host check and any
generated link agree. `ALLOWED_HOSTS` must also list the in-cluster Service name
(`<release>-other-sure.other.svc.cluster.local` and the short form), because the
finance DAG calls the API on that host and Sure answers every other Host header
with an empty `403`; `/up` is excluded from the check, which is why the probes
and the bootstrap wait pass either way.

*Alternatives considered.*

- **Run signup with onboarding temporarily open.** Needs a second values
  revision and leaves a window where anyone reaching the app can create a
  family. Rejected.
- **Call the signup API from the Job.** It returns `403 Registration is
  currently closed` while onboarding is closed and demands mobile device-info
  parameters; flipping the setting to use it is the same window with more
  moving parts.
- **An init container in the web pod.** It runs before the web container's
  `db:prepare`, so it would have to migrate first, and every pod restart would
  repeat a migration path the web entrypoint already owns. The Job waits for
  `/up` instead.

### 5 — The worker waits for `/up`

The web entrypoint owns migrations. Starting Sidekiq concurrently would let it
query a schema that does not exist yet, so the worker polls the web container's
health endpoint on localhost. If web cannot start, worker never does either,
which is the honest signal; a crash-looping Sidekiq would instead look like a
worker problem.

*Alternative considered:* running `db:prepare` in the worker's init container
too. Two concurrent `db:prepare` runs are not a contract this change wants to
depend on, and the worker does not otherwise need the migration lock.

### 6 — Secrets and the stable key

`sure-credentials` carries `SECRET_KEY_BASE`, the owner email, the owner's Dex
user id, and the account and category config the Job materialises;
the database credentials come from
`postgresql-admin-credentials`, read through `secretKeyRef` the way Miniflux
reads it. The Dex client secret is the shared `security_github_client_secret`
state value every other client reads. The key is generated once and never
rotated, because it seeds the Active Record encryption keys; losing it destroys
already-encrypted values.

`sure-redis` carries the composed Valkey URL. `finance-sure` is created by the
Job and is deliberately not in the secrets repo, so a later sync cannot overwrite
the API key it generated.

### 7 — No migration of the Actual data

The budget Sure shows starts as a projection of `silver.finance.transactions`,
written by the pipeline change in `datahub-local-ai`, keyed on `external_id =
stable_id`. Importing the Actual file through Sure's `ActualImport` would write
rows without that key, so the next pipeline run would create duplicates for
every row inside its window. The last Velero filesystem backup of the Actual
volume is the archive.

**Consequence:** transactions the owner recorded in Actual but that never
reached bronze are not carried over. The lake is the intended history, and the
reverse error — a permanently duplicated budget — is worse.

### 8 — Pinned tag, no backup sidecar

The image is pinned by tag (`2026.11.30`), not digest, because Renovate's docker
datasource updates the tag in `_version.yaml` and a digest pin would need the
same edit for no benefit here. It is multi-arch, so no admission policy or node
selector is needed. The upstream `backup` compose profile is not used: CNPG
covers the database and Velero covers the volume.

## Risks / Trade-offs

**[The pod runs two processes and restarts together.]** → Accepted; see
decision 1. A crash in either container restarts the pair.

**[The Actual data is deleted with the release.]** → Accepted and scoped: the
PVC is pruned by ArgoCD after the release is removed. The last daily Velero
backup of the volume is taken before the change, and the lake rebuilds what the
budget needs.

**[`SECRET_KEY_BASE` is unrecoverable if lost.]** → It lives in the private
secrets repo, the same trust boundary as the database password. Rotating it is a
migration, not an edit.

**[The bootstrap Job uses Sure's model API, not its HTTP API.]** → It depends on
`User.lock_first_user_role!`, `role_for_new_family_creator` and `User`/`Family`
validations surviving an upgrade. Accepted: the alternative is a temporary open
signup window or a device-info-laden API call. The Job is idempotent and fails
loudly if the models change.

**[The bootstrap Job can create Secrets in `data`.]** → Kubernetes RBAC cannot
scope `create` by name, so the Role grants create on the namespace's Secrets
while read/update/patch stay on `finance-sure`. A compromised Sure image could
create a Secret it did not have before; it could not read the existing ones. The
Job is the only holder of that ServiceAccount.

**[The category list is a copy of the lake taxonomy.]** → The list and the alias
map live in `sure-credentials`, not in Git, and the Job materialises them. A new
lake category needs the list updated; until then the sync leaves those rows
uncategorised and reports them, so the gap is visible rather than silent.

**[The owner email and Dex user id must match the Dex user.]** → The Job
pre-links the identity by `(provider, uid)`, so a different Dex user id, or a
login through a different Dex connector, falls back to the link form. That form
needs a local password the owner does not have, so the login dead-ends until the
user id is corrected and the Job re-runs. Accepted: the alternative is a stored
password, which this deployment deliberately does not have.

**[No SMTP means no password reset or invite email.]** → Deliberate. The owner
signs in through Dex and the account has no local password to reset.

**[Rules and categories are app-owned, and the API cannot create rules.]** →
The pipeline sends a category id where it has a mapping and leaves the rest
uncategorised. See the `datahub-local-ai` change; this repo only has to provide
the instance and the API key's scope.

## Open Questions

_None._
