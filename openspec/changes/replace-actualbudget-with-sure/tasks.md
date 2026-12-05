# Tasks

- [x] 1.1 Add `sure: sure` to `postgres_extra_databases` in
      `values/global.yaml.gotmpl`, so the CNPG cluster creates the database
      owned by `app`.
- [x] 1.2 Add a `sure` Dex static client to
      `datahub-local-private-config/services_config/inventory.yaml` with
      redirect `https://other-sure.<gateway_hostname>/auth/openid_connect/callback`
      and the shared Dex client secret; remove the `actualbudget` client.
- [x] 1.3 In `datahub-local-secrets`, add `other` to the `namespaces` list of
      `postgresql-admin-credentials` (it currently serves `automation`, `data`
      and `media`). Add `sure-credentials` to `other` with a generated
      `SECRET_KEY_BASE`, the owner email, the owner's Dex identity (the
      connector and the user id Dex logs on login: `github` / `734567`), and the
      account alias and category-name config the bootstrap Job materialises. Add `sure-redis` with
      the composed Valkey URL on logical db 2.
- [x] 1.4 In `datahub-local-secrets`, remove `finance-actual` and the
      `finance-sure` placeholder. The bootstrap Job owns `finance-sure`, so a
      later secrets sync cannot overwrite the generated API key.

- [x] 2.1 Write `releases/other/values/sure.yaml.gotmpl` on `app-template`: one
      controller with `main` (web) and `worker` containers, `Recreate`, the shared
      10Gi `ReadWriteOnce` claim at `/rails/storage`, the Rails env (domain,
      host allow-list, SSL assumption, database, Valkey URL, `SELF_HOSTED`,
      onboarding, OIDC), the worker's `/up` gate, and probes.
- [x] 2.2 Add the Traefik `IngressRoute` and homepage annotations to the same
      file, at `other-sure.<gateway_hostname>`, with the Velero filesystem
      labels on the pod and the claim.
- [x] 2.3 Add `{{ .Values.release_name }}-other-sure` to
      `releases/other/helmfile.yaml.gotmpl` on `app-template`.
- [x] 2.4 Remove the actualbudget release from the helmfile, delete
      `releases/other/values/actualbudget.yaml.gotmpl`, and replace the
      `actualbudget/actual-server` pin with `ghcr.io/we-promise/sure: 2026.11.30`
      in `values/_version.yaml`.
- [x] 2.5 Add `releases/other/files/scripts/sure/bootstrap.rb`, rendered into a
      ConfigMap, and a PostSync Job that waits for `/up`, creates the first
      family and `super_admin` user, one account per alias, the categories and a
      `read_write` API key, and writes the runtime values to a shared
      `emptyDir`. A `kubectl` sidecar applies them as `finance-sure` in `data`.
      The Job must mount no app PVC: the claim is `ReadWriteOnce` and is attached
      to the web pod.
- [x] 2.6 Add `releases/other/templates/sure_bootstrap_rbac.yaml`: a Role in
      `data` granting get/update/patch on `finance-sure` and create on Secrets,
      bound to the bootstrap ServiceAccount in `other`.

- [x] 3.1 Run `helmfile template` in `releases/other` and read the Sure
      manifests: one app pod with two containers and the claim, the worker
      command, the probes, the route, and a bootstrap Job with its ConfigMap,
      `kubectl` sidecar, emptyDir and no app claim, plus the Role/RoleBinding in
      `data`. Record the command's exit status.
- [x] 3.2 Render the CNPG release in `releases/data`
      (`helmfile -l name=…-data-cloudnative-pg-cluster-18 template`) and confirm
      the `sure` Database resource is present. The full namespace render needs
      the OCI registry credential helper, which this host lacks.
- [x] 3.3 Run `openspec validate --all` in this repository.

- [ ] 4.1 Apply the `other` namespace and confirm the pod becomes Ready; check
      that the worker container starts only after `/up` answers.
- [ ] 4.2 Delete the pod and confirm the claim reattaches and uploaded files
      survive; confirm the CNPG backup lists the `sure` database and Velero
      lists the claim.
- [ ] 4.3 Confirm the Job created one family, one passwordless `super_admin`
      user, its linked `openid_connect` identity, one account per alias, the
      categories, the `finance-sync` key, and `finance-sure` with `base_url`,
      `api_key`, `accounts.json` and `categories.json`. Then follow the OIDC
      button and confirm the app opens the family with no password and no link
      form, and that the login page offers no local form.
- [ ] 4.4 Confirm no provider or bank connection is linked to any Sure
      account, and leave it that way.
- [ ] 4.5 Call `GET /api/v1/transactions` with the generated key and confirm it
      returns `200`, and that the `accounts.json` and `categories.json` maps in
      `finance-sure` resolve every configured alias and name.
- [ ] 4.6 Re-sync the release and confirm the bootstrap Job succeeds without
      creating a second user or family.

- [ ] 5.1 Confirm the Job-created accounts match the bank aliases and that
      `finance-sure.accounts.json` carries their UUIDs.
- [ ] 5.2 Confirm the Job-created categories cover the lake taxonomy and that
      `finance-sure.categories.json` carries their UUIDs.
- [ ] 5.3 Take a final Velero filesystem backup of the Actual claim and record
      its backup name, then remove the actualbudget release and confirm its
      claim is pruned.
- [ ] 5.4 Re-run `openspec validate --all` after the deployed state settles.
