# Proposal

## Why

The OpenCode agent keeps everything that makes a session resumable on two Longhorn volumes,
`data` (`/opt/data`) and `workspace` (`/workspace`), and neither is in a backup. A lost volume or a
bad upgrade means rebuilding the agent by hand and losing every session; a worktree that was never
pushed is gone with it. Hermes' `data` volume is already in the daily Velero filesystem schedule,
which is why this change only adds OpenCode, but neither volume has ever been restored, and the
issue's acceptance asks for one restore of each.

`opencode.db` is SQLite in WAL mode, so a raw copy taken while the server is writing can tear, the
same trap the Hermes release already handles with a pre-hook archive. A backup nobody has restored is
an assumption, not a backup.

## What Changes

- Label the `opencode-server` Pod for the existing daily filesystem schedule and annotate both of its
  volumes, `data` and `workspace`, for backup.
- Add a pre-hook that writes a transactionally consistent copy of `opencode.db` through SQLite's
  backup API into `/opt/data/backups/`, keeping the newest three, so the volume backup carries a
  database that opens.
- Record the restore procedure for both agents: a Velero restore of the backup into a scratch
  namespace, which is how an fs-backup restore proves itself without touching the live volumes.

Not changed: the Velero schedules, the backup target and retention, the `hermes` release (its label,
annotations and pre-hook are already in place), and every other release.

## Capabilities

### Modified Capabilities

- `opencode-agent`: the two state volumes join the daily filesystem backup, and the backup runs a
  database-consistent snapshot first.

## Impact

- `releases/automation/values/opencode.yaml.gotmpl`: Pod labels and annotations, a backup ConfigMap and
  its mount on the server.
- `releases/automation/files/scripts/opencode/opencode-backup.py`: the pre-hook script.
- `openspec/specs/opencode-agent/spec.md`: updated by the delta on archive.
- No new Secret, PVC, schedule or image. The next nightly run of `velero-backup-daily-fs` picks the
  Pod up; the restore is run by the owner, because this Pod cannot apply to the cluster.
