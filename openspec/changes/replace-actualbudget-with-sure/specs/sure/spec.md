# Spec Delta

## ADDED Requirements

### Requirement: Sure replaces the Actual Budget release at its own hostname

The `other` namespace SHALL run Sure as `{{ .Values.release_name }}-other-sure`
and SHALL NOT run an `actualbudget` release. Sure SHALL be reachable at
`https://other-sure.<gateway_hostname>` through the namespace's Traefik
`IngressRoute`, and the release SHALL publish a homepage tile at that URL.

#### Scenario: The release is replaced

- **WHEN** the `other` namespace is applied
- **THEN** the Sure release exists and no `actualbudget` release does
- **AND** no `actualbudget` image pin or values file remains

#### Scenario: The route resolves

- **WHEN** the gateway routes `other-sure.<gateway_hostname>` on the secure
  entrypoint
- **THEN** the request reaches the Sure service's HTTP port

#### Scenario: The homepage entry points at Sure

- **WHEN** the homepage reads the release's annotations
- **THEN** it lists Sure, grouped with `other`, linking to the same hostname

### Requirement: Web and worker share one durable volume in one pod

The web process and the Sidekiq worker SHALL run as containers of one pod from
the same image, and both SHALL mount one `ReadWriteOnce` Longhorn claim at
`/rails/storage`. The controller's strategy SHALL be `Recreate`, so a rollout
never asks for a second attachment of the claim. A pod restart SHALL leave the
claim's contents — uploaded files and the runtime stamp — in place.

#### Scenario: Both processes see the same files

- **WHEN** the pod is running
- **THEN** `/rails/storage` in the web container and in the worker container is
  the same mounted claim

#### Scenario: A restart keeps the data

- **WHEN** the pod is deleted and recreated
- **THEN** the claim is reattached and the files written before the restart are
  still present

#### Scenario: A rollout does not deadlock

- **WHEN** the release is updated
- **THEN** the old pod is stopped before the new one mounts the claim

### Requirement: State lives in the platform database and cache

Sure's database SHALL be a `sure` database on the shared CloudNativePG
PostgreSQL 18 cluster, and its cache and queue SHALL use the shared Valkey
instance on a logical database no other consumer uses. The release SHALL NOT
run its own PostgreSQL or Redis workload. The database SHALL be covered by the
cluster's scheduled CNPG backups, and the application claim SHALL carry the
daily Velero filesystem-backup labels.

#### Scenario: The database is provisioned on the shared cluster

- **WHEN** the cluster reconciles the `sure` database
- **THEN** the release connects to it through the cluster's read-write Service

#### Scenario: The queue uses a free logical database

- **WHEN** Sure connects to Valkey
- **THEN** its URL selects a logical database that LiteLLM and Firecrawl do not
  use

#### Scenario: Both stores are backed up

- **WHEN** the daily schedules run
- **THEN** the CNPG backup includes the `sure` database and the Velero
  filesystem backup includes the application claim

### Requirement: Migrations complete before the worker starts

The web container's entrypoint SHALL run `db:prepare` on boot, and the worker
SHALL NOT start Sidekiq until the web container answers `GET /up` on localhost.
A fresh volume SHALL therefore be migrated exactly once, by the process that
owns the entrypoint.

#### Scenario: First boot migrates once

- **WHEN** the pod starts against an empty database
- **THEN** the web container runs the migrations
- **AND** Sidekiq starts only after `/up` answers

#### Scenario: A broken web process does not start a worker

- **WHEN** the web container cannot become healthy
- **THEN** the worker never starts Sidekiq

### Requirement: A bootstrap job seeds the instance and the finance secret

On an instance with no users, a PostSync Job SHALL create exactly one family and
one passwordless user from the owner email in `sure-credentials`, with the
`super_admin` role, and link it to the Dex identity, so the instance ships with
onboarding closed and SSO-only from the first boot. The Job SHALL wait for the web Service to answer `/up`
before running, so the schema exists. The owner email and the Dex user id SHALL match
the Dex identity, so the first SSO login resolves to this account.

The same Job SHALL materialise the finance sync's runtime state from
`sure-credentials`: one `Depository` account per alias in `accounts.json` and one
root category per name in `categories.json`, both matched by name; a `read_write`
API key named `finance-sync`, reusing an active key with that name; and a
`finance-sure` Secret in `data` holding the in-cluster service URL, the API key
and the two alias-to-UUID maps. The release SHALL list that service host in
`ALLOWED_HOSTS` beside the public name, because Rails' DNS-rebinding check
rejects any other Host header and the DAG calls the service directly. It SHALL do so through a Role scoped to `finance-sure` and to
Secret creation in `data`, and SHALL NOT print the password or the API key.

The Job SHALL be idempotent: when the user, an account, a category or the active
API key already exists it reuses it, and a later run writes the same Secret and
creates nothing.

#### Scenario: The first sync creates the owner, its identity, and the finance state

- **WHEN** the release is synced against an empty database
- **THEN** the Job creates one family, one active passwordless `super_admin`
  user, one linked Dex identity, one account per configured alias, one category
  per configured name and one active `finance-sync` key
- **AND** it writes `finance-sure` in `data` with `base_url`, `api_key`,
  `accounts.json` and `categories.json`

#### Scenario: A later sync is a no-op

- **WHEN** the user, accounts, categories and key already exist
- **THEN** the Job exits successfully, creates nothing, and rewrites the same
  Secret

#### Scenario: The job waits for migrations

- **WHEN** the Job starts before the web container answers `/up`
- **THEN** it waits, and does not run the script against an unmigrated database

#### Scenario: The generated secret matches what the DAG reads

- **WHEN** the Job completes
- **THEN** `finance-sure` carries the four keys the finance DAG references
- **AND** the account and category maps resolve every configured alias and name
- **AND** a request to `base_url/api/v1/transactions` with the key answers `200`,
  which also proves `ALLOWED_HOSTS` accepts the service host

### Requirement: Login is Dex OIDC only

Sure SHALL register the Dex static client `sure` with the redirect
`https://other-sure.<gateway_hostname>/auth/openid_connect/callback`, and the
login page SHALL offer OpenID Connect. The owner account SHALL have no local
password: the bootstrap Job SHALL pre-create the OIDC identity for the Dex
identity named by `sure-credentials.owner-dex-user-id` on the connector in
`sure-credentials.owner-dex-connector`, so the first login needs neither a link
form nor a password. Local login SHALL be disabled, including the super-admin
override, and onboarding SHALL be closed so no additional family can be created
locally or through SSO.

#### Scenario: The owner signs in through Dex

- **WHEN** the owner follows the OpenID Connect button and Dex returns the
  pre-linked identity
- **THEN** the app opens that family without a password, link form, or
  confirmation step

#### Scenario: No local login form is offered

- **WHEN** an unauthenticated client opens the login page
- **THEN** it offers OpenID Connect only, and the password form is absent

#### Scenario: An unknown identity creates nothing

- **WHEN** onboarding is closed and a Dex identity with no user is returned
- **THEN** the app creates no family and refuses the login

### Requirement: The image is pinned to a multi-arch release

The release SHALL pin `ghcr.io/we-promise/sure` by tag in
`values/_version.yaml`, and the pinned release SHALL publish both `linux/amd64`
and `linux/arm64`, so the workload needs no architecture selector.

#### Scenario: Either architecture schedules

- **WHEN** the pod is scheduled onto an amd64 or an arm64 node at the pinned tag
- **THEN** the image resolves for that platform

### Requirement: Sure does not run a second transaction fetcher

No Sure provider or bank connection SHALL be configured. The finance pipeline is
the only writer of transactions, because a second fetcher would spend the same
per-account bank budget and mint a second identity for the same payment.

#### Scenario: No provider is connected

- **WHEN** the owner opens the providers page
- **THEN** no bank or data provider is linked to a Sure account

### Requirement: Probes report the real state of each process

The web container SHALL expose startup, readiness and liveness probes against
`GET /up`, with a startup window long enough for the first migration. The worker
container SHALL carry an exec liveness probe that fails when no Sidekiq process
is running, because it has no HTTP surface.

#### Scenario: Web health is the app's own endpoint

- **WHEN** the Rails server is listening
- **THEN** `/up` answers successfully and the readiness probe passes

#### Scenario: A dead worker is reported

- **WHEN** the Sidekiq process exits inside the worker container
- **THEN** its liveness probe fails and the pod is restarted
