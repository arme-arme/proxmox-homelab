#!/bin/bash
# Makes a Minecraft server in its own container.  Run on the Proxmox host:
#   bash setup.sh                install, or update after changing the mods
#   bash setup.sh friends        let friends join from outside through playit.gg
#   bash setup.sh add NAME       let a player join
#   bash setup.sh remove NAME    stop letting a player join
#   bash setup.sh address NAME   show friends' address on Homepage, for example: address my-server.example.gg
#   bash setup.sh password       change the password of the web terminal
#   bash setup.sh new-world      start a new survival world (the old one is kept)
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
NAME=minecraft
STORAGE=local-lvm

die() { echo "STOPPED: $*" >&2; exit 1; }
command -v pct >/dev/null || die "run this on the Proxmox host (pve)."
if grep -rqI '192[.]0[.]2[.]' "$HERE"; then die "these files still have example addresses. Run use-my-addresses.sh first."; fi
ct_id() { { pct list || true; } | awk -v n="$NAME" 'NR>1 && $NF==n {id=$1} END {print id}'; }
running() { pct status "$1" | grep -q running; }
in_ct() { pct exec "$CT" -- "$@"; }
valid_name() { [[ "$1" =~ ^[A-Za-z0-9_]{3,16}$ ]]; }
CT=$(ct_id)

ask_password() { # sets PASSWORD
  local again
  while true; do
    read -rsp "    Password for the web terminal, at least 10 characters (stays invisible): " PASSWORD; echo
    if [ "${#PASSWORD}" -lt 10 ]; then echo "    Too short."; continue; fi
    read -rsp "    The same password again: " again; echo
    if [ "$PASSWORD" = "$again" ]; then return; fi
    echo "    They are not the same."
  done
}
save_password() {
  printf '%s\n' "$PASSWORD" | pct exec "$CT" -- runuser -u minecraft -- /usr/local/bin/mc --set-password
}
wait_for_server() {
  for _ in $(seq 120); do
    if in_ct /usr/local/bin/mc list >/dev/null 2>&1; then return; fi
    sleep 5
  done
  in_ct journalctl -u minecraft -n 25 --no-pager || true
  die "the server did not start within 10 minutes."
}

case "${1:-}" in
  address)
    [[ "${2:-}" =~ ^[A-Za-z0-9.-]{3,100}(:[0-9]{1,5})?$ ]] || die "that is not an address."
    printf '%s\n' "$2" > /etc/minecraft-address
    chmod 644 /etc/minecraft-address
    echo "Homepage now shows friends this address: $2"
    exit 0 ;;
  add|remove|friends|password|new-world)
    [ -n "$CT" ] || die "there is no Minecraft server yet. Run setup.sh first."
    running "$CT" || die "the Minecraft server is off. Start container $CT first." ;;
esac
case "${1:-}" in
  add|remove)
    valid_name "${2:-}" || die "that is not a Minecraft name."
    in_ct /usr/local/bin/mc whitelist "$1" "$2"
    exit 0 ;;
  password)
    ask_password
    save_password
    echo "Password changed."
    exit 0 ;;
  new-world)
    echo "This starts a new survival world. Everybody begins again with nothing."
    echo "The world you have now is put aside, not deleted. Who may join stays the same."
    read -rp "Type new to go on: " answer
    [ "$answer" = new ] || die "nothing was changed."
    read -rp "Seed (just press Enter for a random world): " seed
    [[ "$seed" =~ ^[A-Za-z0-9_\ -]{0,60}$ ]] || die "use only letters, numbers and spaces in the seed. Nothing was changed."
    echo "Saving and stopping the server..."
    pct push "$CT" "$HERE/inside.sh" /root/inside.sh
    in_ct bash /root/inside.sh new-world "$seed"
    echo "Making the new world. The old CPU needs a few minutes..."
    wait_for_server
    echo "NEW WORLD READY. Join with the same address as before."
    exit 0 ;;
  friends)
    echo "Installing playit.gg in container $CT..."
    pct push "$CT" "$HERE/inside.sh" /root/inside.sh
    in_ct bash /root/inside.sh playit
    echo
    echo "Now connect it to your playit.gg account: open the link below in your browser."
    echo
    exec pct exec "$CT" -- playit setup ;;
  "") ;;
  *) die "unknown option: $1" ;;
esac

PLAYER="" PASSWORD=""
if [ -z "$CT" ]; then
  echo "Minecraft needs you to accept its license: https://aka.ms/MinecraftEULA"
  read -rp "Type yes to accept: " answer
  [ "$answer" = yes ] || die "the license was not accepted."
  while ! valid_name "$PLAYER"; do read -rp "Your Minecraft name (Java Edition): " PLAYER; done
fi

echo "1/4 Container..."
if [ -z "$CT" ]; then
  template=$(pveam list local | awk '/debian-13-standard.*amd64/{print $1}' | sort -V | tail -n 1)
  if [ -z "$template" ]; then
    echo "    Downloading Debian 13..."
    pveam update >/dev/null
    file=$(pveam available --section system | awk '/debian-13-standard.*amd64/{print $2}' | sort -V | tail -n 1)
    [ -n "$file" ] || die "Proxmox offers no Debian 13 template."
    pveam download local "$file" >/dev/null
    template=local:vztmpl/$file
  fi
  CT=$(pvesh get /cluster/nextid | tr -d '"')
  # 3 of 4 CPU threads and low priority, so AdGuard always gets its turn
  pct create "$CT" "$template" --hostname "$NAME" --ostype debian --unprivileged 1 --features nesting=1 \
    --cores 3 --cpuunits 50 --memory 4608 --swap 1024 --rootfs "$STORAGE:16" \
    --net0 name=eth0,bridge=vmbr0,ip=dhcp --onboot 0 --startup down=180 \
    --description "Minecraft 1.21.1 with mods. Start and Shutdown here turn the game server on and off." >/dev/null
  echo "    Made container $CT"
else
  echo "    Using container $CT"
fi
running "$CT" || pct start "$CT"
for _ in $(seq 30); do
  if in_ct getent hosts deb.debian.org >/dev/null 2>&1; then break; fi
  sleep 2
done
in_ct getent hosts deb.debian.org >/dev/null || die "the container has no internet."

echo "2/4 Server and mods..."
tar -C "$HERE" -cf /tmp/minecraft-files.tar inside.sh mods.lock.json server
pct push "$CT" /tmp/minecraft-files.tar /root/minecraft-files.tar
rm -f /tmp/minecraft-files.tar
in_ct sh -c 'rm -rf /root/minecraft-files && mkdir /root/minecraft-files && tar -C /root/minecraft-files -xf /root/minecraft-files.tar --no-same-owner && rm /root/minecraft-files.tar'
in_ct bash /root/minecraft-files/inside.sh server
# For the mod list on Homepage, which also works while the server is off
python3 - "$HERE/mods.lock.json" > /etc/minecraft-mods.json <<'PY'
import json, sys
mods = [m for m in json.load(open(sys.argv[1], encoding="utf-8"))["mods"] if not m.get("needed_by") and m.get("about") != "library"]
json.dump([{"name": "".join(c for c in m["name"] if ord(c) < 0x2000).strip(), "note": m.get("about") or m["version"], 
            "url": ("https://www.curseforge.com/minecraft/mc-mods/" if m.get("curseforge") else "https://modrinth.com/mod/") + m["slug"]}
           for m in sorted(mods, key=lambda m: m["name"].lower())], sys.stdout)
PY
chmod 644 /etc/minecraft-mods.json
if ! in_ct test -f /opt/minecraft/console.json; then
  ask_password
  save_password
fi

echo "3/4 Starting. The old CPU needs a few minutes..."
wait_for_server

echo "4/4 Players..."
if [ -n "$PLAYER" ]; then
  in_ct /usr/local/bin/mc whitelist add "$PLAYER" | sed 's/^/    /'
  in_ct /usr/local/bin/mc op "$PLAYER" | sed 's/^/    /'
else
  in_ct /usr/local/bin/mc whitelist list | sed 's/^/    /'
fi

IP=$(in_ct ip -4 -o addr show eth0 | awk '{print $4}' | cut -d/ -f1 | head -n 1)
MAC=$(pct config "$CT" | grep -oP 'hwaddr=\K[0-9A-F:]+')
echo
echo "DONE. Join from home with the address:  $IP"
echo "Reserve it in your router (MAC-IP Bind):  $IP  ->  $MAC"
echo "Start and stop it in Proxmox: container $CT ($NAME), buttons Start and Shutdown."
