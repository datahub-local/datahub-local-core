# Proposal

## Why

`datahub-local/datahub-local#140` replaces Actual Budget with Sure
(`we-promise/sure`, AGPL-3.0). Issue #102 named MoneyMatter for the same job and
is superseded.

The service has to change because the consumer changes. The finance pipeline
reads and writes a budget through Actual's budget file with an unofficial Python
client (`actualpy`), whose create path does not reconcile like the Node
`importTransactions` did — the sync has had to pre-query existing ids and
reconcile payees itself. Sure is a maintained Rails app with a documented HTTP
API, and its `POST /api/v1/transactions` takes a server-enforced idempotency key
(`external_id`, scoped by `source` and account) and returns `200` with the
existing row instead of creating a second one. That is a stronger contract than
the one Actual offers, so the pipeline's dedup stops being the pipeline's
problem.

## What Changes

- Remove the `{{ .Values.release_name }}-other-actualbudget` release, its values
  file and its image pin.
- Add `{{ .Values.release_name }}-other-sure` in `other` on
  `bjw-s-labs/app-template`: one controller with two containers from the same
  image — `web` (`./bin/rails server`) and `worker` (`bundle exec sidekiq`) — a
  10Gi Longhorn `ReadWriteOnce` PVC at `/rails/storage`, and `Recreate`
  rollout. The worker gates on the web container's `/up` before starting
  Sidekiq, because only the web entrypoint runs `db:prepare`.
- Add a `sure` database to the shared CNPG PostgreSQL 18 cluster through
  `postgres_extra_databases`, reached across namespaces at the cluster's `-rw`
  Service. No second Postgres workload.
- Point `REDIS_URL` at the shared Valkey instance on a new logical database
  (db 2), reached across namespaces. No second Valkey workload.
- Register a Dex static client `sure` and configure Sure's OIDC login with the
  callback `https://other-sure.<gateway_hostname>/auth/openid_connect/callback`.
  Onboarding is closed and local login is super-admin-only from the first boot.
- Add a PostSync bootstrap Job that, once the web service answers `/up`, creates
  the first family and super-admin user, one account per bank alias, the lake
  categories and a `read_write` API key, then writes the runtime `finance-sure`
  Secret in `data` through a Role scoped to that Secret. No temporary signup
  window is opened, and the finance DAG needs no manual secret fill. The first
  OIDC login still asks to link the owner's account by confirming the local
  password.
- Publish `https://other-sure.<gateway_hostname>` through the namespace's
  Traefik `IngressRoute` with a homepage tile, and label the app volume for the
  daily Velero filesystem backup.
- Pin `ghcr.io/we-promise/sure:2026.11.30` (verified multi-arch: `linux/amd64`
  and `linux/arm64`) and let Renovate track it.

Not changed: the other `other` releases, the CNPG cluster's roles, extensions,
backup configuration and poolers, the Valkey release's own configuration, and
every other namespace.

## Capabilities

### New Capabilities

- `sure`: the Sure web/worker workload, its database and cache wiring, its
  volume and backup coverage, its login, and its ingress.

### Modified Capabilities

_None._

## Impact

- `releases/other/helmfile.yaml.gotmpl` — drop the actualbudget release, add
  sure.
- `releases/other/values/actualbudget.yaml.gotmpl` — deleted.
- `releases/other/values/sure.yaml.gotmpl` — new.
- `releases/other/files/scripts/sure/bootstrap.rb` — new; rendered into a
  ConfigMap and run by the PostSync Job, which also runs a `kubectl` sidecar to
  write `finance-sure`.
- `releases/other/templates/sure_bootstrap_rbac.yaml` — the bootstrap
  ServiceAccount's Role and RoleBinding in `data`.
- `values/global.yaml.gotmpl` — `postgres_extra_databases.sure`.
- `values/_version.yaml` — replace the `actualbudget/actual-server` pin with
  `ghcr.io/we-promise/sure`.
- `datahub-local-private-config` —
  `services_config/inventory.yaml`: the Dex static client `sure`, replacing
  `actualbudget`.
- `datahub-local-secrets` — add `other` to the namespaces of
  `postgresql-admin-credentials`, and add `sure-credentials` (stable
  `SECRET_KEY_BASE`) and `sure-redis` (the shared Valkey URL); `data`:
  `finance-sure` replaces `finance-actual`.
- `datahub-local-ai` — `replace-actualbudget-with-sure` changes the finance sync
  to write through Sure's API. That change is blocked by this one, because the
  service URL, account ids and API key do not exist until Sure runs.
- The Actual PVC is removed with the release. Its contents are archived by the
  last Velero filesystem backup before the removal and are not otherwise
  migrated; the pipeline rebuilds the budget from `silver.finance.transactions`.

## Non-goals

- No migration of the Actual budget's contents. There is no importer in this
  change; the data model the owner reads becomes a projection of the lake.
- No Sure provider or bank connection, no paid data provider, no AI/LLM keys.
  The finance pipeline is the only writer.
- No SMTP. Password resets and invites are not sent; the owner signs in with
  Dex and keeps the local super-admin password as break-glass.
- No mobile app, desktop app, MCP endpoint or backup sidecar. CNPG backups and
  Velero cover durability.
