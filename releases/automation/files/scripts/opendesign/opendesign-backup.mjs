#!/usr/bin/env node
// Write a database-consistent copy of OpenDesign's state before Velero copies
// the volume. app.sqlite runs in WAL mode, so a raw copy can tear; the SQLite
// backup API snapshots it while the daemon keeps writing. The newest three
// snapshots are kept.

import Database from "better-sqlite3";
import fs from "node:fs";
import path from "node:path";

const dataDir = process.env.OD_DATA_DIR || "/data";
const source = path.join(dataDir, "app.sqlite");
const backups = path.join(dataDir, "backups");
const KEEP = 3;

if (!fs.existsSync(source)) {
  console.log(`no database at ${source}; nothing to snapshot`);
  process.exit(0);
}

fs.mkdirSync(backups, { recursive: true });
for (const stale of fs.readdirSync(backups)) {
  if (stale.endsWith(".partial")) fs.rmSync(path.join(backups, stale), { force: true });
}

const stamp = new Date().toISOString().replace(/[-:]/g, "").replace(/\..*$/, "").replace("T", "-");
const target = path.join(backups, `opendesign-backup-${stamp}.sqlite`);
const partial = `${target}.partial`;
const db = new Database(source, { readonly: true, fileMustExist: true });
try {
  await db.backup(partial);
  fs.renameSync(partial, target);
} finally {
  db.close();
  fs.rmSync(partial, { force: true });
}

const snapshots = fs
  .readdirSync(backups)
  .filter((name) => /^opendesign-backup-.*\.sqlite$/.test(name))
  .sort();
for (const old of snapshots.slice(0, Math.max(0, snapshots.length - KEEP))) {
  fs.rmSync(path.join(backups, old), { force: true });
}

console.log(`wrote ${target}`);
