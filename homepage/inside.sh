#!/bin/sh
# Runs inside the Homepage container.  Usage: inside.sh install | restore
set -eu
umask 077
NEW=/root/homepage-new
BACKUPS=/root/homepage-backups
FILES="settings.yaml widgets.yaml services.yaml bookmarks.yaml docker.yaml proxmox.yaml custom.css custom.js"

CID=""
DIR=""
# Docker first: its settings can sit in the same folder as a normal install.
if command -v docker >/dev/null 2>&1; then
  CID=$(docker ps --format '{{.ID}} {{.Image}} {{.Names}}' | grep -i homepage | head -n 1 | cut -d' ' -f1)
fi
if [ -n "$CID" ]; then
  DIR=$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/app/config"}}{{.Source}}{{end}}{{end}}' "$CID")
elif [ -d /opt/homepage/config ]; then
  DIR=/opt/homepage/config
else
  echo "Could not find where Homepage keeps its settings."; exit 1
fi

get() { # get FILE DEST: copy a live file out, if it exists
  if [ -n "$DIR" ]; then
    if [ -f "$DIR/$1" ]; then cat "$DIR/$1" > "$2"; fi
  else
    docker cp "$CID:/app/config/$1" "$2" >/dev/null 2>&1 || true
  fi
}
put() { # put SRC FILE: overwrite in place, so the file keeps its owner
  if [ -n "$DIR" ]; then
    [ -f "$DIR/$2" ] || { : > "$DIR/$2"; chown --reference="$DIR" "$DIR/$2"; }
    cat "$1" > "$DIR/$2"
    case "$2" in services.yaml|proxmox.yaml) chmod 600 "$DIR/$2" ;; esac
  else
    docker cp "$1" "$CID:/app/config/$2" >/dev/null
  fi
}
restart() {
  if [ -n "$CID" ]; then docker restart "$CID" >/dev/null; else systemctl restart homepage; fi
}

case "$1" in
  install)
    B="$BACKUPS/$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$B"
    for f in $FILES; do get "$f" "$B/$f"; done
    [ -s "$B/services.yaml" ] || { echo "Backup failed, nothing was changed."; exit 1; }
    echo "$B" > "$BACKUPS/latest"
    echo "Old settings saved in $B"
    if [ -z "$DIR" ]; then
      echo "NOTE: this Docker setup has no config folder outside the container,"
      echo "      so updating Homepage would reset the page."
    fi
    for f in $FILES; do put "$NEW/$f" "$f"; done
    rm -rf "$NEW"
    restart
    ;;
  restore)
    B=$(cat "$BACKUPS/latest")
    for f in $FILES; do
      if [ -f "$B/$f" ]; then put "$B/$f" "$f"
      elif [ "$f" = custom.js ]; then : > "$B/empty"; put "$B/empty" "$f"   # the older page had none
      fi
    done
    restart
    echo "Old settings are back."
    ;;
  *) echo "Usage: inside.sh install | restore"; exit 1 ;;
esac
