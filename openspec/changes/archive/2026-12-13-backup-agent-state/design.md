# Design

## Context

`velero-backup-daily-fs` runs at 00:00, includes every namespace, and selects Pods labelled
`backup.velero.io/custom-backup-daily-fs: "true"`. For those Pods, `backup.velero.io/backup-volumes`
names the volumes to copy with kopia, `snapshotMoveData: true` moves the data to the
`velero-s3-backup` location, and the backup expires after 240h. Hermes, n8n and Sure already use it;
Hermes' 10Gi PVC has a completed `PodVolumeBackup` from each of the last four nightly runs, so the
schedule is proven on this cluster.

The OpenCode server mounts `data` at `/opt/data` (`HOME`, so OpenCode's state, including
`opencode.db` under `~/.local/share/opencode/`) and `workspace` at `/workspace` (repositories and
worktrees). The server is a single replica with `Recreate`, so the two RWO volumes are never shared.

## Decisions

### 1 — Reuse the daily filesystem schedule

A dedicated schedule would duplicate the storage location, the retention and the alert family for two
more volumes. The label is the schedule's own opt-in switch, and every existing stateful workload
joins it the same way. One schedule also means one backup name to restore from.

### 2 — Both volumes are backed up

`data` is the session and configuration state. `workspace` is the checkouts a session is working in;
a re-clone recovers the committed history but not an unpushed branch or an in-flight worktree that a
session id still points at. Kopia stores only changed blocks, so the second volume costs a full copy
once, not 20Gi every night.

### 3 — The pre-hook snapshots through SQLite's backup API

A raw copy of a live WAL-mode database can tear, which is why the Hermes release runs
`hermes backup` first. OpenCode has no such command and the image has no `sqlite3` binary. Python
3.11 is in the image, and its `sqlite3.Connection.backup` takes a transactionally consistent copy while
the server keeps writing. Adding a `sqlite3` CLI instead would be an adapter-image change in another
repository for one call.

The script writes `backups/opencode-backup-<timestamp>.db` inside `data`, keeps the newest three, and
lets the volume backup carry it. That mirrors Hermes: no second storage location to configure, and the
snapshot travels with the volume it belongs to. If the image ever loses `python3`, the hook fails and
Velero marks the backup `PartiallyFailed` instead of silently copying a torn database.

### 4 — No post-restore hook

n8n has a post-restore hook because its backup volume (`/scratch`) is separate from the volume that
holds the SQLite database; the hook re-imports the exported workflows and credentials into the running
instance. OpenCode's backup is the state volumes themselves. Velero's filesystem restore fills them
through its `restore-wait` init container before the application containers start, so the server comes
up on the restored state and there is nothing to import.

The one case a hook could cover is a live `opencode.db` that will not open after the copy. The Pod
annotation form of the init-container restore hook cannot do it: Velero builds that container from
the image, name and command annotations only, with none of the Pod's volumes mounted. The other route
is a `RestoreSpec` hook with an explicit `volumeMounts` entry and an inline repair command, which is a
per-restore YAML to save one manual check on a rare event. Hermes is the same: its archive travels
inside the restored volume, and `hermes import` is manual because the gateway must be stopped.

## Restore

Run by the owner from a machine with the Velero CLI; this Pod cannot apply to the cluster. Prove it in
a scratch namespace first, so the live volumes and the running workloads are untouched:

```bash
kubectl create namespace restore-test
velero restore create hermes-restore-test \
  --from-backup <backup-name> \
  --include-namespaces automation \
  --namespace-mappings automation:restore-test \
  --include-resources persistentvolumeclaims,pods,serviceaccounts \
  --selector app.kubernetes.io/instance=datahub-local-core-automation-hermes
```

and the same with `app.kubernetes.io/instance=datahub-local-core-automation-opencode`. An fs-backup
restore needs the Pod: Velero injects its restore init container before the main containers start, so
the volume is filled even if the main container then fails on a Secret the scratch namespace does
not have.

Check `kubectl -n automation get podvolumerestore -l velero.io/restore-name=<restore>` reports
`Completed`, then mount the restored PVC in the scratch namespace and read the files back: for Hermes
`/opt/data/sessions/sessions.json` and the newest `backups/hermes-backup-*.zip`; for OpenCode
`.local/share/opencode/opencode.db` and the newest `backups/opencode-backup-*.db`. Delete the scratch
namespace afterwards.

Recovery in place is the same restore with `automation` as the target: scale the workload to zero,
delete the PVC (the volume is already lost, and Velero skips a PVC that still exists), restore the
PVC and Pod, and scale the Deployment back. If Hermes' restored `state.db` does not open, run
`hermes import` with the newest archive before starting the gateway. If OpenCode's restored
`opencode.db` does not open, replace it with the newest `backups/opencode-backup-*.db` and remove the
`-wal` and `-shm` files beside it.

## Risks

- The first backup copies the whole 20Gi workspace; later runs upload only changed blocks. The nightly
  window is wide, but the first run is the slow one.
- A restore of only one volume leaves the pair inconsistent (a session id pointing at a worktree that
  is not there). Restore both volumes of a workload together.
- The scratch-namespace restore needs a Longhorn volume of the same size, so the cluster needs that
  headroom while the test runs.
