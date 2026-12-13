#!/bin/bash
# Puts the customized dashboard on Homepage.  Run on the Proxmox host:
#   bash setup.sh            install or update
#   bash setup.sh restore    go back to the settings from before the last install
set -euo pipefail
umask 077

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HOMEPAGE_IP=192.168.0.178
HOMEPAGE=http://$HOMEPAGE_IP:3000
ADGUARD=http://192.168.0.131
PVE_USER=homepage@pve
PVE_TOKEN=dashboard
SECRETS=/root/.homepage-secrets     # readable by root only

die() { echo "STOPPED: $*" >&2; exit 1; }
command -v pct >/dev/null || die "run this on the Proxmox host (pve)."

echo "1/5 Looking for the Homepage container..."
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

echo "2/5 Read-only Proxmox key for the dashboard..."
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

echo "3/5 AdGuard login, for the blocked-ads numbers..."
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

echo "4/5 Installing the new page..."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cp "$HERE"/config/* "$TMP"/
yaml_quote() { printf '%s' "${1//\'/\'\'}"; }
s=$(cat "$TMP/services.yaml")
if [ -z "$ADGUARD_USER" ]; then
  s=$(sed '/ADGUARD-WIDGET-BEGIN/,/ADGUARD-WIDGET-END/d' <<<"$s")
fi
node=$(hostname -s); u=$(yaml_quote "$ADGUARD_USER"); p=$(yaml_quote "$ADGUARD_PASS")
s=${s//@@PVE_SECRET@@/"$PVE_SECRET"}
s=${s//@@PVE_NODE@@/"$node"}
s=${s//@@ADGUARD_USER@@/"$u"}
s=${s//@@ADGUARD_PASS@@/"$p"}
printf '%s\n' "$s" > "$TMP/services.yaml"

pct exec "$CT" -- mkdir -p /root/homepage-new
for f in settings.yaml widgets.yaml services.yaml bookmarks.yaml custom.css; do
  pct push "$CT" "$TMP/$f" "/root/homepage-new/$f" --perms 600
done
pct exec "$CT" -- sh /root/homepage-inside.sh install

echo "5/5 Waiting for Homepage to come back (up to 2 minutes)..."
ok=""
for _ in $(seq 60); do
  sleep 2
  services=$(curl -s -m 5 "$HOMEPAGE/api/services" || true)
  if [[ "$services" == *'"AdGuard Home"'* ]]; then ok=1; break; fi
done
problems=$(curl -s -m 5 "$HOMEPAGE/api/validate" || true)
if [ -z "$ok" ] || [ "$problems" != "[]" ]; then
  echo "    Something is wrong: ${problems:-no answer}. Putting the old page back."
  pct exec "$CT" -- sh /root/homepage-inside.sh restore
  die "the new page did not load, the old one was restored."
fi
echo
echo "DONE. Open $HOMEPAGE and press Ctrl+F5."
