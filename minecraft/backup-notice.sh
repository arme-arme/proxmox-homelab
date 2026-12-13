#!/bin/bash
# Warns players in the chat 5 minutes, 1 minute and 30 seconds before every scheduled Proxmox backup of the Minecraft server.
#   cmd /c "ssh root@SERVER bash -s < backup-notice.sh"          installs it, or updates it
#   cmd /c "ssh root@SERVER bash -s off < backup-notice.sh"      takes it out again
main() {
set -uo pipefail
NAME=minecraft
HOOK=${HOOK:-/usr/local/bin/minecraft-backup-notice}
die() { echo; echo "STOPPED: $*"; echo "=== end"; exit 1; }

command -v pvesh >/dev/null || die "run this on the Proxmox host (pve)."
CT=$(pct list | awk -v n="$NAME" 'NR>1 && $NF==n {print $1}')
[ -n "$CT" ] || die "there is no Minecraft container."

# One line for every backup job that includes the Minecraft container
JOBS=$(pvesh get /cluster/backup --output-format json | python3 -c '
import json, sys
ct = sys.argv[1]
for j in json.load(sys.stdin):
    ids = [x for x in str(j.get("vmid") or "").replace(";", ",").replace(" ", ",").split(",") if x]
    skipped = [x for x in str(j.get("exclude") or "").replace(";", ",").replace(" ", ",").split(",") if x]
    if ct in ids or (str(j.get("all", 0)).lower() in ("1", "true") and ct not in skipped):
        keep = j.get("prune-backups") or "(setting of the storage)"
        if isinstance(keep, dict): keep = ",".join("%s=%s" % kv for kv in sorted(keep.items()))
        on = str(j.get("enabled", 1)).lower() in ("1", "true")
        print("|".join(str(x) for x in (j["id"], j.get("schedule") or j.get("starttime") or "?", j.get("mode", "snapshot"),
              j.get("storage", "?"), keep, "on" if on else "OFF", j.get("script") or "-")))
' "$CT") || die "could not read the backup jobs."
[ -n "$JOBS" ] || die "no backup job includes container $CT. Make one in Datacenter > Backup first."

if [ "${1:-}" = off ]; then
  while IFS='|' read -r id _ _ _ _ _ script; do
    [ "$script" = "$HOOK" ] && { pvesh set "/cluster/backup/$id" --delete script || die "could not change job $id."; }
  done <<<"$JOBS"
  rm -f "$HOOK"
  echo "The chat warnings are off. The backups go on as before."; echo "=== end"; return 0
fi

echo "1/3 Writing the script..."
cat > "$HOOK.new" <<'HOOK_END'
#!/bin/bash
# Proxmox runs this around a backup job: warns players in the chat first, and tells them when it's over.
# It always ends without an error, so it can never stop a backup.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin   # Proxmox starts it with an empty environment
CT=@@CT@@
BEFORE="300 60 30"                          # seconds before the backup

mc() { timeout 25 pct exec "$CT" -- /usr/local/bin/mc "$@" </dev/null 2>/dev/null; }
players() { # how many are playing. "?" when the server is on but too busy to answer, which counts as somebody
  local n
  pct status "$CT" 2>/dev/null | grep running >/dev/null || { echo 0; return; }
  n=$(mc list | sed -n 's/.*There are \([0-9]*\) of a max.*/\1/p' | head -n 1)
  echo "${n:-?}"
}
say() { # say COLOR TEXT
  mc tellraw @a "[{\"text\":\"[Backup] \",\"color\":\"$1\",\"bold\":true},{\"text\":\"$2\",\"color\":\"white\",\"bold\":false}]" >/dev/null
  echo "Chat: $2"
}
in_words() { if [ "$1" -ge 120 ]; then echo "$(( $1 / 60 )) minutes"; elif [ "$1" = 60 ]; then echo "1 minute"; else echo "$1 seconds"; fi; }

case "${1:-}" in
  job-start)
    first=${BEFORE%% *}
    end=$(( $(date +%s) + first ))
    for left in $BEFORE; do
      wait=$(( end - left - $(date +%s) ))
      [ "$wait" -gt 0 ] && sleep "$wait"
      # Nobody there, or the server is off: no reason to wait
      if [ "$(players)" = 0 ]; then echo "Nobody is playing, so the backup starts now."; exit 0; fi
      case $left in
        "$first") say gold "The server makes a backup in $(in_words "$left"). You can keep playing, but it may lag for a moment." ;;
        *)        say gold "Backup in $(in_words "$left"). Please close chests and machines, and stay somewhere safe." ;;
      esac
    done
    wait=$(( end - $(date +%s) ))
    [ "$wait" -gt 0 ] && sleep "$wait"
    say red "Backup starting now."
    mc save-all flush >/dev/null            # so the backup has the newest state of the world
    ;;
  backup-end)
    [ "${3:-}" = "$CT" ] && [ "$(players)" != 0 ] && say green "Backup finished. Have fun!" ;;
  backup-abort)
    [ "${3:-}" = "$CT" ] && [ "$(players)" != 0 ] && say red "The backup didn't work this time. The game isn't affected." ;;
esac
exit 0
HOOK_END
sed -i "s/@@CT@@/$CT/" "$HOOK.new" && bash -n "$HOOK.new" && chmod 755 "$HOOK.new" && mv "$HOOK.new" "$HOOK" || die "could not write $HOOK."

echo "2/3 Connecting it to your backup job..."
while IFS='|' read -r id when mode storage keep on script; do
  if [ "$script" != - ] && [ "$script" != "$HOOK" ]; then die "job $id already uses another script: $script"; fi
  pvesh set "/cluster/backup/$id" --script "$HOOK" </dev/null || die "could not change job $id."
  echo "    Job $id: schedule \"$when\", mode $mode, storage $storage, keeps $keep, $on"
  [ "$mode" = snapshot ] || echo "    WARNING: mode \"$mode\" interrupts the game. Change it to Snapshot: Datacenter > Backup > Edit > Mode"
done <<<"$JOBS"

echo "3/3 Trying the chat..."
if ! pct status "$CT" | grep running >/dev/null; then
  echo "    The Minecraft server is off, so I can't try the chat now. The script is installed anyway."
else
  ANSWER=$(timeout 25 pct exec "$CT" -- /usr/local/bin/mc tellraw @a '[{"text":"[Backup] ","color":"green","bold":true},{"text":"Test: players now get a warning here before every backup.","color":"white","bold":false}]' 2>&1 </dev/null)
  echo "    The server answered: $ANSWER"
  case "$ANSWER" in
    Done.) echo "    You should see the test message in the chat." ;;
    "No player was found"*) echo "    Correct: the message is valid, but nobody is playing right now." ;;
    *) echo "    WARNING: that is not the answer I expected." ;;
  esac
fi
echo "ALL DONE"
echo "=== end"
}
main "$@" </dev/null
exit
