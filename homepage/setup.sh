#!/bin/bash
# Puts the customized dashboard on Homepage.  Run on the Proxmox host:
#   bash setup.sh            install or update
#                            (run it again after adding a VM, LXC or Docker container)
#   bash setup.sh restore    go back to the page from before the last install
#   bash setup.sh no-alerts  turn the service checks and their notifications off
set -euo pipefail
umask 077

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HOMEPAGE_IP=192.0.2.12
HOMEPAGE=http://$HOMEPAGE_IP:3000
ADGUARD=http://192.0.2.11
WATCH=http://192.0.2.10:9105
PVE_USER=homepage@pve
PVE_TOKEN=dashboard
SECRETS=/root/.homepage-secrets     # readable by root only

die() { echo "STOPPED: $*" >&2; exit 1; }
command -v pct >/dev/null || die "run this on the Proxmox host (pve)."
if grep -rqI '192[.]0[.]2[.]' "$HERE"; then die "these files still have example addresses. Run use-my-addresses.sh first."; fi

if [ "${1:-}" = no-alerts ]; then
  systemctl disable --now homelab-watch
  for id in main external; do systemctl disable -q --now "homelab-disk@$id" 2>/dev/null || true; done
  echo "Service checks are off. Run setup.sh again to turn them back on."
  exit 0
fi

# With Homepage's own login on, step 7 would take the login page for a broken page.
if [ "${1:-}" != restore ] &&
   [ "$(curl -s -o /dev/null -m 8 -w '%{http_code}' "$HOMEPAGE/api/services" || true)" = 307 ]; then
  die "Homepage's login is on, and nothing was changed. Run homepage-password.sh off, then this, then homepage-password.sh on."
fi

echo "1/7 Looking for the Homepage container..."
CT=""
for id in $(pct list | awk 'NR>1 && $2=="running"{print $1}'); do
  ips=$(pct exec "$id" -- ip -4 -o addr </dev/null 2>/dev/null || true)
  if [[ "$ips" == *" $HOMEPAGE_IP/"* ]]; then CT=$id; break; fi
done
[ -n "$CT" ] || die "no running container has the address $HOMEPAGE_IP."
echo "    Found it: container $CT"

pct push "$CT" "$HERE/inside.sh" /root/homepage-inside.sh
if [ "${1:-}" = restore ]; then
  pct exec "$CT" -- sh /root/homepage-inside.sh restore
  exit 0
fi

PVE_SECRET="" ADGUARD_USER="" ADGUARD_PASS=""
if [ -f "$SECRETS" ]; then . "$SECRETS"; fi
save_secrets() {
  declare -p PVE_SECRET ADGUARD_USER ADGUARD_PASS | sed 's/^declare -[-a-z]* //' > "$SECRETS"
  chmod 600 "$SECRETS"
}

echo "2/7 Read-only Proxmox key for the dashboard..."
pve_ok() {
  [ -n "$PVE_SECRET" ] || return 1
  local out
  out=$(printf 'Authorization: PVEAPIToken=%s!%s=%s\n' "$PVE_USER" "$PVE_TOKEN" "$PVE_SECRET" |
    curl -sk -m 10 -H @- https://127.0.0.1:8006/api2/json/cluster/resources) || return 1
  [[ "$out" == *'"node"'* ]]
}
if pve_ok; then
  echo "    Already there and working"
else
  pveum user list --output-format json | grep -q "\"$PVE_USER\"" ||
    pveum user add "$PVE_USER" --comment "Homepage dashboard, read-only"
  pveum user token remove "$PVE_USER" "$PVE_TOKEN" >/dev/null 2>&1 || true
  out=$(pveum user token add "$PVE_USER" "$PVE_TOKEN" --privsep 1 --output-format json)
  PVE_SECRET=$(grep -oP '"value"\s*:\s*"\K[0-9a-fA-F-]{36}' <<<"$out") || die "Proxmox gave no key."
  pveum acl modify / --users "$PVE_USER" --roles PVEAuditor
  pveum acl modify / --tokens "$PVE_USER!$PVE_TOKEN" --roles PVEAuditor
  sleep 2
  pve_ok || die "the new Proxmox key does not work."
  save_secrets
  echo "    Created and working"
fi

echo "3/7 AdGuard login, for the blocked-ads numbers..."
adguard_code() {
  local up="$ADGUARD_USER:$ADGUARD_PASS"
  up=${up//\\/\\\\}; up=${up//\"/\\\"}
  printf 'user = "%s"\n' "$up" |
    curl -s -m 10 -K - -o /dev/null -w '%{http_code}' "$ADGUARD/control/stats" || true
}
if [ -n "$ADGUARD_USER" ] && [ "$(adguard_code)" = 200 ]; then
  echo "    Saved login still works"
else
  for try in 1 2 3; do
    read -rp "    AdGuard username (just Enter = skip the numbers): " ADGUARD_USER
    if [ -z "$ADGUARD_USER" ]; then ADGUARD_PASS=""; break; fi
    read -rsp "    AdGuard password (stays invisible): " ADGUARD_PASS; echo
    code=$(adguard_code)
    if [ "$code" = 200 ]; then echo "    Login works"; break; fi
    echo "    That did not work (code $code)."
    ADGUARD_USER="" ADGUARD_PASS=""
  done
  save_secrets
fi

echo "4/7 Looking at disks, VMs, LXCs and Docker containers..."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/config"
NODE=$(hostname -s)
# The disks: the one Proxmox runs from, and the external one if the file server was set up
MAIN=$(lsblk -nsrpo NAME,TYPE "$(findmnt -no SOURCE /)" | awk '$2=="disk" && !d {d=$1} END {print d}' || true)
MAIN_LINK=""
for link in /dev/disk/by-id/ata-* /dev/disk/by-id/nvme-* /dev/disk/by-id/*; do
  if [ -n "$MAIN" ] && [ "$(readlink -f "$link")" = "$MAIN" ]; then MAIN_LINK=$link; break; fi
done
EXTERNAL=$(awk '$1 ~ /^UUID=/ && $2=="/mnt/external" {sub("UUID=","",$1); print $1; exit}' /etc/fstab)
size() { lsblk -bdno SIZE "$1" 2>/dev/null | awk '{printf "%d GB", $1/1e9 + 0.5}' || true; }
python3 - "$MAIN_LINK" "$(size "$MAIN")" "$EXTERNAL" "$(size "/dev/disk/by-uuid/$EXTERNAL")" > "$TMP/disks.json" <<'PY'
import json, sys
link, size, uuid, external_size = sys.argv[1:]
disks = []
if link:
    disks.append({"id": "main", "name": "Main SSD", "about": "Inside the laptop, %s. Proxmox runs from it" % size,
                  "link": link, "mount": "/", "test": "/var/tmp"})
if uuid:
    disks.append({"id": "external", "name": "External SSD", "about": "On USB, %s. Network drive and backups" % (external_size or "not connected"),
                  "link": "/dev/disk/by-uuid/" + uuid, "mount": "/mnt/external", "test": "/mnt/external"})
json.dump(disks, sys.stdout, indent=2)
PY
pvesh get /cluster/resources --type vm --output-format json > "$TMP/guests.json"
pct exec "$CT" -- docker ps -a --format '{{.Names}}' </dev/null > "$TMP/containers" || true
MC_ID=$({ pct list || true; } | awk 'NR>1 && $NF=="minecraft" {id=$1} END {print id}')
MC_IP=""
if [ -n "$MC_ID" ]; then
  MC_IP=$(pct exec "$MC_ID" -- ip -4 -o addr show eth0 </dev/null 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n 1 || true)
  # The server is off: use the address from last time
  if [ -z "$MC_IP" ] && [ -f /etc/homelab-watch.json ]; then
    MC_IP=$(grep -oP '"minecraft": "http://\K[0-9.]+' /etc/homelab-watch.json || true)
  fi
  if [ -n "$MC_IP" ]; then echo "    Minecraft server: container $MC_ID, $MC_IP"
  else echo "    Minecraft is off and its address is unknown: start it and run this again to get its tab"; fi
fi
python3 - "$TMP" "$MC_ID" "$MC_IP" <<'PY'
import json, os, subprocess, sys
tmp = sys.argv[1]
node = subprocess.run(["hostname", "-s"], capture_output=True, text=True).stdout.strip()
disks = [{k: d[k] for k in ("id", "name", "about")} for d in json.load(open(tmp + "/disks.json"))]
guests = json.load(open(tmp + "/guests.json"))
containers = open(tmp + "/containers").read().split()
found = {"node": node, "disks": disks, "guests": guests, "containers": containers}
if sys.argv[3]:
    found["minecraft"] = {"id": int(sys.argv[2]), "ip": sys.argv[3]}
    if os.path.exists("/etc/minecraft-address"):  # written by: minecraft-server/setup.sh address NAME
        found["minecraft"]["address"] = open("/etc/minecraft-address").read().strip()
json.dump(found, open(tmp + "/found.json", "w"))
print("    Found %d disk(s), %d VM/LXC(s), %d Docker container(s)" % (len(disks), len(guests), len(containers)))
PY

echo "5/7 Service checks and notifications..."
FIRST=""
[ -f /etc/systemd/system/homelab-watch.service ] || FIRST=1
[ -f /etc/temp-alert.conf ] || die "the temperature alert is not installed, and notifications use its channel."
python3 - "$HERE/watch/homelab-watch.json" "$TMP/found.json" > "$TMP/watch.json" <<'PY'
import json, sys
cfg, found = (json.load(open(p)) for p in sys.argv[1:3])
for c in cfg["checks"]:
    if c["type"] == "docker":
        c["containers"] = found["containers"]
for d in found["disks"]:
    cfg["checks"].append({"id": "disk-" + d["id"], "name": d["name"], "type": "disk", "bad": "Disk problem: ", "good": "Disk is OK again: ",
                          "target": "/run/homelab-disk/%s.json" % d["id"], "note": "Details are on the dashboard."})
if found.get("minecraft"):
    cfg["minecraft"] = "http://%s:9106/stats.json" % found["minecraft"]["ip"]
if not found["containers"]:
    cfg["checks"] = [c for c in cfg["checks"] if c["type"] != "docker"]
json.dump(cfg, sys.stdout, indent=2)
PY
install -m 755 "$HERE/watch/homelab-watch" /usr/local/bin/homelab-watch
install -m 755 "$HERE/watch/homelab-disk" /usr/local/bin/homelab-disk
install -m 644 "$HERE/watch/homelab-disk@.service" /etc/systemd/system/homelab-disk@.service
install -m 600 "$TMP/disks.json" /etc/homelab-disks.json
mkdir -p /usr/local/share/homelab-watch
chmod 755 /usr/local/share/homelab-watch
install -m 644 "$HERE/watch/console.html" /usr/local/share/homelab-watch/console.html
install -m 644 "$TMP/watch.json" /etc/homelab-watch.json
install -m 644 "$HERE/watch/homelab-watch.service" /etc/systemd/system/homelab-watch.service
mkdir -p /etc/systemd/system/temp-alert.service.d
install -m 644 "$HERE/watch/temp-alert-heartbeat.conf" /etc/systemd/system/temp-alert.service.d/heartbeat.conf
systemctl daemon-reload
DISKS=$(python3 -c 'import json; print(*[d["id"] for d in json.load(open("/etc/homelab-disks.json"))])')
for id in $DISKS; do
  systemctl enable -q "homelab-disk@$id"
  systemctl restart "homelab-disk@$id"
done
systemctl start temp-alert.service || echo "    WARNING: the temperature check itself failed"
systemctl enable -q homelab-watch
systemctl restart homelab-watch
ok=""
for _ in $(seq 15); do
  sleep 2
  watch=$(curl -s -m 5 "$WATCH/status.json" || true)
  if [[ "$watch" == *'"checks"'* && "$watch" != *'"waiting"'* ]]; then ok=1; break; fi
done
[ -n "$ok" ] || { journalctl -u homelab-watch -n 15 --no-pager || true; die "the service checks did not start."; }
echo "    Running"
if [ -n "$FIRST" ]; then
  echo -n "    "; /usr/local/bin/homelab-watch --test || true
fi

echo "6/7 Installing the new page..."
export PVE_SECRET ADGUARD_USER ADGUARD_PASS
python3 -c '
import json, os, sys
f = json.load(open(sys.argv[1]))
f.update(secret=os.environ["PVE_SECRET"], adguard_user=os.environ["ADGUARD_USER"], adguard_pass=os.environ["ADGUARD_PASS"])
json.dump(f, sys.stdout)' "$TMP/found.json" | python3 "$HERE/render.py" "$HERE/config" "$TMP/config"
pct exec "$CT" -- mkdir -p /root/homepage-new
for f in "$TMP"/config/*; do
  pct push "$CT" "$f" "/root/homepage-new/$(basename "$f")" --perms 600
done
pct exec "$CT" -- sh /root/homepage-inside.sh install

echo "7/7 Waiting for Homepage to come back (up to 2 minutes)..."
ok=""
for _ in $(seq 60); do
  sleep 2
  services=$(curl -s -m 5 "$HOMEPAGE/api/services" || true)
  if [[ "$services" == *'"Storage and containers"'* ]]; then ok=1; break; fi
done
problems=$(curl -s -m 5 "$HOMEPAGE/api/validate" || true)
if [ -z "$ok" ] || [ "$problems" != "[]" ]; then
  echo "    Something is wrong: ${problems:-no answer}. Putting the old page back."
  pct exec "$CT" -- sh /root/homepage-inside.sh restore
  die "the new page did not load, the old one was restored."
fi

echo "    The page works. Checking all services once more..."
for _ in $(seq 30); do
  watch=$(curl -s -m 5 "$WATCH/status.json" || true)
  if [[ "$watch" == *'"checks"'* && "$watch" != *'"offline"'* ]]; then break; fi
  sleep 3
done
echo
echo "Service checks right now:"
curl -s -m 5 "$WATCH/status.json" | python3 -c '
import json, sys
for c in json.load(sys.stdin)["checks"]:
    print("    %-20s %s" % (c["name"], c["state"]))'
if [ -n "$DISKS" ]; then
  echo
  echo "Disks (the first speed test takes about half a minute):"
  for _ in $(seq 40); do
    waiting=""
    for id in $DISKS; do grep -q "speed, tested\|Not working\|Don't use" "/run/homelab-disk/$id.json" 2>/dev/null || waiting=1; done
    [ -n "$waiting" ] || break
    sleep 3
  done
  python3 - $DISKS <<'PY' || true
import json, sys
for d in sys.argv[1:]:
    try:
        r = json.load(open("/run/homelab-disk/%s.json" % d))
    except (OSError, ValueError):
        print("    %s: no result yet. See: journalctl -u homelab-disk@%s" % (d, d)); continue
    print("    %s: %s" % (d, r["state"]))
    for row in r["details"]:
        print("        %-32s %s" % (row["name"], row["note"]))
    try:
        raw = json.load(open("/var/lib/homelab-disk/%s.json" % d)).get("raw") or []
    except (OSError, ValueError):
        raw = []
    print("        everything it reports: " + "; ".join("%s %s=%s (%s)" % tuple(v) for v in raw))
PY
fi
echo
echo "DONE. Open $HOMEPAGE and press Ctrl+F5."
