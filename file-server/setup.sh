#!/bin/bash
# Turns the external SSD into a network folder for Windows.  Run on the Proxmox host:
#   bash setup.sh test        checks the USB connection, only reads (add "long" for about 10 minutes)
#   bash setup.sh erase       ERASES the external SSD and makes one empty partition
#   bash setup.sh             makes the file server (or repairs it) on the prepared SSD
#   bash setup.sh password    change the password of the network folder
#   bash setup.sh eject       stop everything that uses the SSD, so it can be unplugged
#   bash setup.sh reconnect   use it again after plugging it back in
set -euo pipefail

MODEL="SPCC Solid State Disk"   # only a USB disk with exactly this model is ever touched
LABEL=external
MOUNT=/mnt/external
NAME=files
STORAGE=external                # its name in Proxmox, for backups
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

die() { echo "STOPPED: $*" >&2; exit 1; }
command -v pct >/dev/null || die "run this on the Proxmox host (pve)."
if grep -rqI '192[.]0[.]2[.]' "$HERE"; then die "these files still have example addresses. Run use-my-addresses.sh first."; fi
ct_id() { { pct list || true; } | awk -v n="$NAME" 'NR>1 && $NF==n {id=$1} END {print id}'; }
CT=$(ct_id)

find_disk() { # sets DISK to the one USB disk with the right model, or stops
  local name tran type model found=()
  while read -r name; do
    tran=$(lsblk -dno TRAN "$name" | xargs); type=$(lsblk -dno TYPE "$name" | xargs); model=$(lsblk -dno MODEL "$name" | xargs)
    if [ "$type" = disk ] && [ "$tran" = usb ] && [ "$model" = "$MODEL" ]; then found+=("$name"); fi
  done < <(lsblk -dpno NAME)
  [ "${#found[@]}" -gt 0 ] || die "the external SSD ($MODEL) is not connected."
  [ "${#found[@]}" -eq 1 ] || die "more than one disk matches: ${found[*]}. Leave only one connected."
  DISK=${found[0]}
}

usb_problems() { # usb_problems SINCE: how often the connection failed since that moment
  journalctl -k --since "@$1" --no-pager 2>/dev/null |
    grep -cE 'I/O error|reset (high|full|super)[a-zA-Z0-9 -]*speed|USB disconnect|timing out command|error -[0-9]+' || true
}
check_connection() { # check_connection [GB]: only reads; returns 1 when the connection isn't good enough
  local start ok=1 port took gb=${1:-1}
  port=$(readlink -f "/sys/block/$(basename "$DISK")" | grep -oE '[0-9]+-[0-9.]+' | tail -n 1 || true)
  echo "Testing $DISK on USB port ${port:-unknown}. This only reads $gb GB, about $(( gb > 1 ? gb / 2 : 1 )) minute(s)..."
  sleep 3
  start=$(date +%s)
  timeout -k 5 $(( gb * 120 )) dd if="$DISK" of=/dev/null bs=1M count=$(( gb * 1000 )) iflag=direct 2>/dev/null || ok=0
  took=$(( $(date +%s) - start )); problems=$(usb_problems "$start")
  if [ "$ok" = 1 ] && [ "$problems" = 0 ]; then
    echo "GOOD: $gb GB without a single problem, about $(( gb * 1000 / (took > 0 ? took : 1) )) MB per second."
    return 0
  fi
  echo "BAD: the connection had $problems problem(s)$( [ "$ok" = 1 ] || echo " and the reading failed")."
  echo "Try another USB port, a hub with its own power plug, or the other adapter."
  return 1
}

ask_password() { # sets PASSWORD
  local again
  while true; do
    read -rsp "    Password for the network folder, at least 10 characters (stays invisible): " PASSWORD; echo
    if [ "${#PASSWORD}" -lt 10 ]; then echo "    Too short."; continue; fi
    read -rsp "    The same password again: " again; echo
    if [ "$PASSWORD" = "$again" ]; then return; fi
    echo "    They are not the same."
  done
}
save_password() {
  printf '%s\n%s\n' "$PASSWORD" "$PASSWORD" | pct exec "$CT" -- /usr/bin/smbpasswd -s -a files >/dev/null
}
start_ct() { pct status "$CT" | grep -q running || pct start "$CT"; }

case "${1:-}" in
  test)
    echo "Plug in the SSD now, if you haven't yet. Waiting up to 1 minute..."
    for _ in $(seq 30); do if (find_disk) >/dev/null 2>&1; then break; fi; sleep 2; done
    find_disk
    if [ "${2:-}" = long ]; then check_connection 20 || exit 1; else check_connection || exit 1; fi
    exit 0 ;;
  erase)
    find_disk
    # Anything in use is not an empty spare disk
    mounts=$(lsblk -nro MOUNTPOINTS "$DISK"); types=$(lsblk -nro TYPE "$DISK"); systems=$(lsblk -nro FSTYPE "$DISK")
    [ -n "$types" ] || die "could not read $DISK."
    if [ -n "$(tr -d '[:space:]' <<<"$mounts")" ]; then die "$DISK is in use right now. Run: bash setup.sh eject"; fi
    if grep -vxE 'disk|part' <<<"$types" >/dev/null; then die "$DISK is used by LVM, RAID or encryption."; fi
    if grep -E 'LVM2_member|zfs_member|linux_raid_member' <<<"$systems" >/dev/null; then die "$DISK belongs to a storage pool."; fi
    echo "This disk will be erased:"
    echo
    lsblk -o NAME,SIZE,FSTYPE,LABEL,TRAN,MODEL "$DISK"
    echo
    echo "EVERYTHING on it will be gone, and this cannot be undone."
    echo "Your Proxmox disk is not touched."
    read -rp "Type  ERASE SPCC  to continue: " answer
    [ "$answer" = "ERASE SPCC" ] || die "nothing was changed."
    check_connection || die "nothing was erased, because the connection isn't reliable."
    echo "Erasing..."
    START=$(date +%s)
    # One step for the whole disk: old partitions and what was in them, then one new partition
    echo 'type=linux' | sfdisk -q --wipe always --wipe-partitions always --label gpt "$DISK"
    udevadm settle
    PART=$(lsblk -nrpo NAME,TYPE "$DISK" | awk '$2=="part"{print $1}')
    [ -n "$PART" ] && [ "$(wc -l <<<"$PART")" = 1 ] || die "the new partition did not appear."
    echo "Formatting..."
    mkfs.ext4 -q -m 0 -L "$LABEL" "$PART"
    udevadm settle
    [ "$(usb_problems "$START")" = 0 ] || die "the connection dropped while erasing. Run the test on another USB port, then erase again."
    echo "Done: one empty partition of $(lsblk -dno SIZE "$PART" | xargs)."
    exit 0 ;;
  password)
    [ -n "$CT" ] || die "there is no file server yet."
    start_ct; ask_password; save_password
    echo "Password changed."
    exit 0 ;;
  eject)
    if [ -n "$CT" ] && pct status "$CT" | grep -q running; then pct shutdown "$CT" --timeout 60; fi
    if pvesm status 2>/dev/null | grep -q "^$STORAGE "; then pvesm set "$STORAGE" --disable 1; fi
    if mountpoint -q "$MOUNT"; then sync; umount "$MOUNT" || die "something still uses the SSD, for example a running backup."; fi
    echo "You can unplug the SSD now."
    exit 0 ;;
  ""|reconnect) ;;
  *) die "unknown option: $1" ;;
esac

echo "1/4 SSD..."
find_disk
PART=$(lsblk -nrpo NAME,LABEL "$DISK" | awk -v l="$LABEL" '$2==l{print $1}')
[ -n "$PART" ] || die "the SSD is not prepared yet. Run first: bash setup.sh erase"
UUID=$(blkid -s UUID -o value "$PART")
mkdir -p "$MOUNT"
if ! mountpoint -q "$MOUNT"; then
  # While the SSD is missing nothing can be written here, which would fill up the Proxmox disk
  chattr +i "$MOUNT" 2>/dev/null || true
fi
if ! grep -q "UUID=$UUID " /etc/fstab; then
  cp /etc/fstab "/etc/fstab.before-external-$(date +%Y%m%d%H%M%S)"
  sed -i "\\# $MOUNT #d" /etc/fstab
  # nofail: Proxmox also starts without the SSD
  echo "UUID=$UUID $MOUNT ext4 defaults,noatime,nofail,x-systemd.device-timeout=30s,x-systemd.before=pve-guests.service 0 2" >> /etc/fstab
  systemctl daemon-reload
fi
mountpoint -q "$MOUNT" || mount "$MOUNT"
mountpoint -q "$MOUNT" || die "the SSD could not be connected."
mkdir -p "$MOUNT/files" "$MOUNT/proxmox"
# User 1000 inside the container is user 101000 here
chown 101000:101000 "$MOUNT/files"
echo "    Ready: $(df -h --output=avail "$MOUNT" | tail -n 1 | xargs) free"

echo "2/4 Writing and reading 300 MB as a test..."
T=$MOUNT/.write-test
BEGAN=$(date +%s)
head -c 300M /dev/urandom > /tmp/write-test
START=$(date +%s%N); cp /tmp/write-test "$T"; sync "$T"; TOOK=$(( ($(date +%s%N) - START) / 1000000 ))
echo 3 > /proc/sys/vm/drop_caches
cmp -s /tmp/write-test "$T" || { rm -f "$T" /tmp/write-test; die "the data came back damaged. Don't use this SSD or adapter."; }
rm -f "$T" /tmp/write-test
echo "    Correct, about $(( 300000 / (TOOK > 0 ? TOOK : 1) )) MB per second"
[ "$(usb_problems "$BEGAN")" = 0 ] || die "the USB connection dropped during the test. Don't keep files on it like this. Run: bash setup.sh eject"

echo "3/4 Place for Proxmox backups..."
if pvesm status 2>/dev/null | grep -q "^$STORAGE "; then
  pvesm set "$STORAGE" --disable 0
else
  # is_mountpoint: Proxmox sees it as offline while the SSD is missing
  pvesm add dir "$STORAGE" --path "$MOUNT/proxmox" --is_mountpoint "$MOUNT" --content backup --prune-backups keep-last=3
fi
echo "    Storage \"$STORAGE\" is in Proxmox"

echo "4/4 File server..."
if [ -z "$CT" ]; then
  ask_password
  template=$(pveam list local | awk '/debian-13-standard.*amd64/{print $1}' | sort -V | tail -n 1)
  [ -n "$template" ] || die "the Debian 13 template is missing."
  CT=$(pvesh get /cluster/nextid | tr -d '"')
  pct create "$CT" "$template" --hostname "$NAME" --ostype debian --unprivileged 1 --features nesting=1 \
    --cores 2 --memory 512 --swap 256 --rootfs local-lvm:4 --net0 name=eth0,bridge=vmbr0,ip=dhcp --onboot 1 \
    --mp0 "$MOUNT/files,mp=/srv/files" --description "Network folder on the external SSD" >/dev/null
  echo "    Made container $CT"
fi
start_ct
for _ in $(seq 30); do if pct exec "$CT" -- getent hosts deb.debian.org >/dev/null 2>&1; then break; fi; sleep 2; done
if ! pct exec "$CT" -- test -f /etc/samba/.ready; then
  [ -n "${PASSWORD:-}" ] || ask_password
  echo "    Installing (a few minutes)..."
  pct push "$CT" "$HERE/smb.conf" /root/smb.conf
  pct push "$CT" "$HERE/inside.sh" /root/inside.sh
  pct exec "$CT" -- bash /root/inside.sh
  save_password
  pct exec "$CT" -- touch /etc/samba/.ready
fi

IP=$(pct exec "$CT" -- ip -4 -o addr show eth0 | awk '{print $4}' | cut -d/ -f1 | head -n 1)
MAC=$(pct config "$CT" | grep -oP 'hwaddr=\K[0-9A-F:]+')
echo
echo "DONE."
echo "In Windows Explorer, type this into the address bar:   \\\\$IP\\files"
echo "User name:  files      Password: the one you just chose"
echo "Reserve it in your router (MAC-IP Bind):  $IP  ->  $MAC"
