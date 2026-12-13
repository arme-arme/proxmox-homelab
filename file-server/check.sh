#!/bin/bash
# Shows why Proxmox is stuck. Changes nothing and never reads from the disks themselves.
echo "=== time, load"; date; uptime
echo "=== disks (from the kernel's own list)"
for d in /sys/block/sd*; do
  [ -e "$d" ] || continue
  bus=internal; readlink -f "$d" | grep -q /usb && bus=USB
  echo "${d##*/} $bus $(cat "$d/device/model") state=$(cat "$d/device/state") inflight=$(tr -s ' ' < "$d/inflight") timeout=$(cat "$d/device/timeout")"
done
grep -E '^/dev/(sd|mapper)' /proc/mounts
echo "=== USB devices"; timeout 5 lsusb
echo "=== processes waiting on a disk (state D)"
ps -eo pid,ppid,stat,etime,wchan:32,args | awk 'NR==1 || $3 ~ /^D/' | cut -c1-170
echo "=== disk tools running"
ps -eo pid,ppid,stat,etime,wchan:32,args | grep -E 'smartctl|lsblk|pvs|vgs|lvs|sgdisk|blkid|zpool|udevadm|pvesm' | grep -v grep | cut -c1-170
echo "=== pvedaemon / pvestatd / pveproxy"
ps -eo pid,ppid,stat,etime,wchan:32,args | grep -E 'pvedaemon|pvestatd|pveproxy' | grep -v grep | cut -c1-170
for s in pvedaemon pvestatd pveproxy; do echo "$s $(systemctl is-active $s)"; done
echo "=== kernel stacks of stuck processes"
for p in $(ps -eo pid,stat | awk '$2 ~ /^D/ {print $1}' | head -6); do echo "-- $p $(tr '\0' ' ' < /proc/$p/cmdline | cut -c1-100)"; head -12 /proc/$p/stack; done 2>/dev/null
echo "=== kernel messages about disks and USB"
timeout 20 journalctl -k -b --no-pager -o short-iso | grep -iE 'usb [0-9]|usb-storage|uas|sd [0-9]|\bsd[a-z]\b|I/O error|ext4|blocked for more|reset' | tail -60 | cut -c1-200
echo "=== Proxmox messages"
timeout 20 journalctl -b -u pvedaemon -u pvestatd -u pveproxy --no-pager -o short-iso | tail -25 | cut -c1-220
echo "=== end"
