#!/bin/bash
# Gets Proxmox going again after the USB adapter of the external SSD froze, and tests the same or another adapter.
# Needs no keyboard:   cmd /c "ssh root@SERVER bash -s < repair.sh"
# It never formats anything. The file check only does the repairs that are always safe.
main() {
set -uo pipefail
MOUNT=/mnt/external
STORAGE=external
NAME=files
SYS=${SYS:-/sys}; ETC=${ETC:-/etc}; BYUUID=${BYUUID:-/dev/disk/by-uuid}; PAUSE=${PAUSE:-2}
DROP=${DROP:-/proc/sys/vm/drop_caches}; WORK=$(mktemp -d "${TMP_DIR:-/var/tmp}/repair.XXXXXX") || { echo "STOPPED: no room for temporary files"; return 1; }
RULE=$ETC/smart_drivedb.h
ANOTHER="Unplug the SSD, put it in another adapter, and run the same command again."

die() { echo; echo "STOPPED: $*"; rm -rf "$WORK"; echo "=== end"; exit 1; }
wait_for() { # wait_for TIMES COMMAND...
  local n=$1 i; shift
  for (( i = 0; i < n; i++ )); do "$@" && return 0; sleep "$PAUSE"; done
  return 1
}
limited() { # limited SECONDS COMMAND...: output goes to $WORK/out. A frozen disk can't hold this script up
  local n=$1 pid; shift
  "$@" > "$WORK/out" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    [ "$n" -gt 0 ] || { kill -9 "$pid" 2>/dev/null; return 124; }
    sleep 1; n=$(( n - 1 ))
  done
  wait "$pid"
}
usb_disks() { # the USB disks that are connected
  local d
  for d in "$SYS"/block/sd*; do
    [ -e "$d" ] && [[ "$(readlink -f "$d")" == */usb* ]] && echo "${d##*/}"
  done
}
no_usb_disk() { [ -z "$(usb_disks)" ]; }
stuck() { ps -eo stat=,args= | grep -v grep | grep -E '^D.*(/pvs |smartctl|vzdump|jbd2/sd|usb-storage)|task UPID:[^ ]*:vzdump:'; }
nothing_stuck() { [ -z "$(stuck)" ]; }
partition_there() { [ -e "$BYUUID/$UUID" ]; }
problems() { journalctl -k --since "@$1" --no-pager 2>/dev/null | grep -cE 'I/O error|reset (high|full|super)[a-zA-Z0-9 -]*speed|USB disconnect|timing out command|error -[0-9]+|EXT4-fs error'; }
write_and_compare() {
  head -c 500M /dev/urandom > "$WORK/data" && cp "$WORK/data" "$MOUNT/.repair-test" && sync "$MOUNT/.repair-test" || return 1
  echo 3 > "$DROP"
  cmp "$WORK/data" "$MOUNT/.repair-test"
}

UUID=$(awk -v m="$MOUNT" '$1 ~ /^UUID=/ && $2==m {sub("UUID=","",$1); print $1; exit}' "$ETC/fstab")
[ -n "$UUID" ] || die "the external SSD is not in $ETC/fstab."
CT=$(pct list | awk -v n="$NAME" 'NR>1 && $NF==n {print $1}')

echo "1/5 No more health questions to the old adapter..."
if ! grep -qs '0x152d:0x2329' "$RULE"; then
  [ -e "$RULE" ] && cp "$RULE" "$RULE.before-external"
  cat >> "$RULE" <<'RULE_END'
// JMicron JM20329: health questions freeze this USB adapter, so smartctl must leave it alone
{ "USB: ; JMicron JM20329", "0x152d:0x2329", "", "", "" },
RULE_END
fi
# smartctl's exit code is the number of matches here, so only its text counts
SHOWN=$(smartctl -P showall 0x152d:0x2329 2>&1)
if grep -m 1 'USB Type' <<<"$SHOWN" | grep -q unsupported; then
  echo "    Done. The Proxmox disk itself is still checked as before."
else
  rm -f "$RULE"; [ -e "$RULE.before-external" ] && mv "$RULE.before-external" "$RULE"
  echo "    That did not work, so I took it out again. Going on, but don't use the old adapter. smartctl said:"
  head -n 12 <<<"$SHOWN" | sed 's/^/      /'
fi

echo "2/5 Letting go of the frozen adapter..."
if ! no_usb_disk; then
  echo
  echo "    >>> UNPLUG THE SSD'S USB CABLE FROM THE LAPTOP NOW <<<   (waiting up to 10 minutes)"
  echo
  wait_for 300 no_usb_disk || die "a USB disk is still connected ($(usb_disks | xargs)). Unplug it and run the same command again."
fi
echo "    Unplugged. Waiting for the stuck programs to finish, up to 4 minutes..."
wait_for 120 nothing_stuck || { stuck | cut -c1-150
  die "something is still stuck. Leave the SSD unplugged, shut the server down normally, then start it again."; }
if [ -n "$CT" ]; then
  pct shutdown "$CT" --timeout 40 --forceStop 1 >/dev/null 2>&1
  pct status "$CT" | grep stopped >/dev/null || die "the file server container $CT does not stop."
fi
while mountpoint -q "$MOUNT"; do limited 60 umount "$MOUNT" || die "something still uses $MOUNT."; done
systemctl restart pvedaemon
echo "    Proxmox is free again."

echo "3/5 Connecting again..."
echo
echo "    >>> PUT THE SSD IN THE OTHER ADAPTER AND PLUG IT IN <<<   (waiting up to 10 minutes)"
echo
wait_for 300 partition_there || { echo "    USB disks I can see: $(usb_disks | xargs)"; lsusb
  die "I can't find your partition on the SSD through this adapter. Proxmox and Minecraft work without it. $ANOTHER"; }
udevadm settle; sleep "$PAUSE"
DISK=$(basename "$(readlink -f "$BYUUID/$UUID")")
echo "    Found it as $DISK. USB devices:"; lsusb | grep -v 'root hub' | sed 's/^/      /'
SINCE=$(date +%s)
while mountpoint -q "$MOUNT"; do limited 60 umount "$MOUNT" || die "could not free the SSD for the file check."; done
echo "    Checking its files for damage..."
limited 600 e2fsck -f -p "$BYUUID/$UUID"; rc=$?
sed 's/^/      /' "$WORK/out"
[ "$rc" != 124 ] || die "this adapter froze during the file check. $ANOTHER"
[ "$rc" -le 1 ] || die "the file check needs a closer look (code $rc). I left the SSD unused, nothing was deleted."
limited 60 mount "$MOUNT" && mountpoint -q "$MOUNT" || die "the SSD could not be connected. $ANOTHER"

echo "4/5 Testing..."
for i in 1 2 3; do
  BEGAN=$(date +%s)
  limited 60 pvesh get "/nodes/$(hostname)/disks/list" --output-format json || die "the Disks page doesn't load with this adapter. $ANOTHER"
  grep -q '"/dev/sd' "$WORK/out" || die "the Disks page shows no disks."
  echo "    Disks page, try $i: $(( $(date +%s) - BEGAN )) seconds"
done
limited 300 write_and_compare; rc=$?
N=$(problems "$SINCE")
if [ "$rc" != 0 ] || [ "$N" != 0 ]; then
  [ "$rc" = 0 ] || echo "    The test file could not be written, or came back damaged (code $rc)."
  limited 20 rm -f "$MOUNT/.repair-test"; limited 60 umount "$MOUNT"
  die "this adapter is not reliable ($N USB problems in this test). $ANOTHER"
fi
rm -f "$MOUNT/.repair-test"
echo "    500 MB written and read back correctly, no USB problems"

echo "5/5 File server..."
[ -n "$CT" ] && { pct start "$CT" || die "the file server did not start."; }
pvesm status | awk -v s="$STORAGE" '$1==s {print "    Proxmox storage " $1 ": " $3}'
echo
echo "=== files on the SSD"
find "$MOUNT/files" "$MOUNT/proxmox" -mindepth 1 -maxdepth 3 -printf '%TY-%Tm-%Td %TH:%TM %12s  %P\n' | head -40
echo "=== containers"; pct list
echo "=== leftovers of the failed backup"
for c in $(pct list | awk 'NR>1{print $1}'); do pct config "$c" | grep '^lock' | sed "s/^/container $c: /"; pct listsnapshot "$c" | grep vzdump | sed "s/^/container $c: /"; done
lvs --noheadings -o lv_name 2>/dev/null | grep snap_
rm -rf "$WORK"
echo "ALL DONE"
echo "=== end"
}
main "$@" </dev/null
exit
