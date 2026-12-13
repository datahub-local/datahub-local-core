# Tasks

## 1. Backup configuration

- [x] 1.1 Label the `opencode-server` Pod `backup.velero.io/custom-backup-daily-fs: "true"`.
- [x] 1.2 Annotate `backup.velero.io/backup-volumes: data,workspace` and set the pre-hook command,
  container and 15-minute timeout.
- [x] 1.3 Add `releases/automation/files/scripts/opencode/opencode-backup.py`: SQLite backup-API
  snapshot into `/opt/data/backups`, newest three kept, non-zero exit on failure.
- [x] 1.4 Ship the script as a chart `configMap` and mount it read-only at
  `/opt/opencode/opencode-backup.py` on the server.

## 2. Specification

- [x] 2.1 Add the backup requirement to the `opencode-agent` delta and archive the change, so
  `openspec/specs/opencode-agent/spec.md` is true after the merge.
- [x] 2.2 Leave the `hermes-gateway` backup requirement untouched: its label, annotations and
  `hermes backup` pre-hook are already in place.

## 3. Verification

- [x] 3.1 The script was run against a WAL-mode SQLite database in a scratch `HOME`: four runs left
  three snapshots, and `pragma integrity_check` on the newest returned `ok`.
- [x] 3.2 `helmfile template` in `releases/automation` renders the Pod label, both volume names, the
  pre-hook command and the mounted ConfigMap.
- [x] 3.3 `openspec validate --all` passes.
- [ ] 3.4 [UNVERIFIED] The next nightly `velero-backup-daily-fs` run creates a completed
  `PodVolumeBackup` for both OpenCode PVCs and completes with a run of the pre-hook. It is 00:00 in
  the cluster's timezone, after this branch; the Pod cannot trigger a backup.
- [ ] 3.5 [UNVERIFIED] A restore of the Hermes and OpenCode backups into a scratch namespace completes
  and the files are read back. This Pod cannot apply to the cluster; the owner runs the procedure in
  `design.md` and reports the two restore names.
