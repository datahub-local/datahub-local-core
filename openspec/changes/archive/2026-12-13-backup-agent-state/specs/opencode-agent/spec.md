# Spec Delta

## ADDED Requirements

### Requirement: The state volumes are backed up through a database-consistent snapshot

The `opencode-server` Pod SHALL carry `backup.velero.io/custom-backup-daily-fs: "true"` and annotate
both volumes, `data` and `workspace`, in `backup.velero.io/backup-volumes`, so the existing daily
Velero filesystem backup copies them. A pre-hook SHALL write a copy of
`$HOME/.local/share/opencode/opencode.db` through SQLite's backup API to
`/opt/data/backups/opencode-backup-<timestamp>.db` before the volume copy starts, keeping the newest
three, because a raw copy of a live WAL-mode database can tear. The hook SHALL run in the server
container, SHALL be bounded by a 15-minute timeout, and SHALL exit non-zero when the copy fails, so a
torn database is a failed backup rather than a silent one.

#### Scenario: A daily backup carries a consistent database

- **WHEN** the daily filesystem backup runs
- **THEN** the pre-hook exits only after writing a database-consistent snapshot under `/opt/data/backups`
- **AND** the backup copies both `data` and `workspace`
- **AND** earlier snapshots beyond the newest three are pruned

#### Scenario: The snapshot opens

- **WHEN** the newest `opencode-backup-*.db` is opened
- **THEN** `pragma integrity_check` returns `ok`
- **AND** its session rows match the database at the time the hook ran

#### Scenario: A fresh volume is not a failure

- **WHEN** the pre-hook runs before `opencode.db` exists
- **THEN** it exits 0 without writing a snapshot
- **AND** the backup still carries the volume

#### Scenario: A failed snapshot fails the backup

- **WHEN** the copy cannot be written
- **THEN** the hook exits non-zero
- **AND** Velero reports the backup as `PartiallyFailed`, not `Completed`
