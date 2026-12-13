#!/bin/sh
# Saves the world before every start and keeps the newest 5 copies.
set -eu
cd "${MC_HOME:-/opt/minecraft}"
[ -d world ] || exit 0
mkdir -p backups
name="backups/world-$(date +%Y%m%d-%H%M%S).tar.zst"
tar --zstd -cf "$name.part" world
mv "$name.part" "$name"
rm -f backups/*.part
ls -1t backups/world-*.tar.zst | tail -n +6 | while read -r old; do rm -f "$old"; done
