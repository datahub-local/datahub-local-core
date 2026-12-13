#!/usr/bin/env python3
"""Write a database-consistent copy of OpenCode's state before Velero copies the volume.

A raw copy of a live WAL-mode SQLite database can tear, and opencode.db is where
every session lives. SQLite's backup API takes a transactionally consistent copy
while the server keeps writing, so the nightly filesystem backup carries a
snapshot that opens. The newest three are kept; the volume backup carries them.
"""

import glob
import os
import sqlite3
import sys
import tempfile
import time

HOME = os.environ.get("HOME", "/opt/data")
DATABASE = os.path.join(HOME, ".local", "share", "opencode", "opencode.db")
BACKUPS = os.path.join(HOME, "backups")
KEEP = 3


def main() -> int:
    if not os.path.exists(DATABASE):
        print(f"no database at {DATABASE}; nothing to snapshot")
        return 0

    os.makedirs(BACKUPS, exist_ok=True)
    # A hook killed by its timeout leaves the temp file behind; clear it here so
    # the volume backup does not accumulate partials.
    for stale in glob.glob(os.path.join(BACKUPS, "*.partial")):
        os.remove(stale)
    target = os.path.join(BACKUPS, f"opencode-backup-{time.strftime('%Y%m%d-%H%M%S')}.db")
    handle, partial = tempfile.mkstemp(dir=BACKUPS, suffix=".partial")
    os.close(handle)
    try:
        source = sqlite3.connect(DATABASE, timeout=60)
        copy = sqlite3.connect(partial)
        with copy:
            source.backup(copy)
        copy.close()
        source.close()
        os.replace(partial, target)
    finally:
        if os.path.exists(partial):
            os.remove(partial)

    for stale in sorted(glob.glob(os.path.join(BACKUPS, "opencode-backup-*.db")))[:-KEEP]:
        os.remove(stale)

    print(f"wrote {target}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
