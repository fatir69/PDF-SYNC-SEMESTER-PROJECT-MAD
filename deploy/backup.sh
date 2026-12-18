#!/usr/bin/env bash
# Daily snapshot of the sync database and PDFs; keeps the last 14 days.
# PDFs are hard-linked: a file never changes under its hash name, so each snapshot costs almost no space.
set -euo pipefail
DATA=${DATA_DIR:-/opt/pdf-sync/apps/server/data}
DEST=${BACKUP_DIR:-/var/backups/pdf-sync}
snap="$DEST/$(date +%F)"

rm -rf "$snap"
mkdir -p "$snap"
node -e 'require("node:sqlite").backup(new (require("node:sqlite").DatabaseSync)(process.argv[1]), process.argv[2])' "$DATA/sync.sqlite" "$snap/sync.sqlite"
cp -al "$DATA/pdfs" "$snap/pdfs"
ls -1d "$DEST"/*/ | head -n -14 | xargs -r rm -rf
echo "backup written to $snap"
