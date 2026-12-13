#!/bin/bash
# Runs inside the Minecraft container, started by setup.sh.
#   inside.sh server      install or update the Minecraft server
#   inside.sh playit      install playit.gg, so friends can join through a normal address
#   inside.sh new-world [SEED]   put the world aside and start a new one in survival
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8 PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
MC=/opt/minecraft
NEOFORGE=21.1.268
NEOFORGE_SHA256=6e9da1f350ab34b303ebdec2d446389bd176632d84b61f7ba52eb5a80086c8ff
PLAYIT=v2.1.0
PLAYIT_SHA256=756e820938d0832bd14bc28eea00552a3626863bbf6c853f8214b4ec6134fc61

fetch() { # fetch URL SHA256 DEST
  curl -fsSL --retry 3 -o "$3" "$1"
  echo "$2  $3" | sha256sum -c --quiet || { rm -f "$3"; echo "Wrong checksum: $1"; exit 1; }
}

case "${1:-}" in
  server)
    echo "    Updating Debian and installing Java (a few minutes)..."
    apt-get -qq update
    apt-get -qq -y full-upgrade >/dev/null
    apt-get -qq -y install --no-install-recommends openjdk-21-jre-headless python3 ca-certificates curl nftables zstd unattended-upgrades >/dev/null
    printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' > /etc/apt/apt.conf.d/20auto-upgrades
    id minecraft >/dev/null 2>&1 || useradd --system --home-dir "$MC" --create-home --shell /usr/sbin/nologin minecraft
    as() { (cd "$MC" && runuser -u minecraft -- "$@"); }

    install -m 644 "$HERE/server/nftables.conf" /etc/nftables.conf
    systemctl enable -q nftables
    systemctl restart nftables

    systemctl stop minecraft mc-stats 2>/dev/null || true
    if [ ! -f "$MC/libraries/net/neoforged/neoforge/$NEOFORGE/unix_args.txt" ]; then
      echo "    Installing NeoForge $NEOFORGE for Minecraft 1.21.1..."
      fetch "https://maven.neoforged.net/releases/net/neoforged/neoforge/$NEOFORGE/neoforge-$NEOFORGE-installer.jar" \
        "$NEOFORGE_SHA256" "$MC/installer.jar"
      chown minecraft: "$MC/installer.jar"
      as java -jar installer.jar --installServer . >"$MC/install.log" 2>&1 || { tail -n 20 "$MC/install.log"; exit 1; }
      rm -f "$MC/installer.jar" "$MC/installer.jar.log"
    fi
    echo "    Getting the mods..."
    install -m 644 "$HERE/mods.lock.json" "$MC/mods.lock.json"
    install -m 755 "$HERE/server/get-mods.py" "$MC/get-mods.py"
    as python3 get-mods.py mods.lock.json mods

    echo "eula=true" > "$MC/eula.txt"   # setup.sh asked first
    install -m 755 "$HERE/server/backup.sh" "$MC/backup.sh"
    [ -f "$MC/.settings-done" ] || {    # later changes by hand are kept
      install -m 644 "$HERE/server/user_jvm_args.txt" "$MC/user_jvm_args.txt"
      sed "s/@@RCON@@/$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')/" "$HERE/server/server.properties" > "$MC/server.properties"
      touch "$MC/.settings-done"
    }
    chown minecraft: "$MC"/*.txt "$MC/server.properties"
    chmod 600 "$MC/server.properties"
    install -m 755 "$HERE/server/mc" /usr/local/bin/mc
    sed "s/@@NEOFORGE@@/$NEOFORGE/" "$HERE/server/minecraft.service" > /etc/systemd/system/minecraft.service
    install -m 644 "$HERE/server/mc-stats.service" /etc/systemd/system/mc-stats.service
    systemctl daemon-reload
    systemctl enable -q minecraft mc-stats
    systemctl start --no-block minecraft
    systemctl restart mc-stats
    ;;
  playit)
    if ! command -v playit >/dev/null; then
      fetch "https://github.com/playit-cloud/playit-agent/releases/download/$PLAYIT/playit_amd64.deb" "$PLAYIT_SHA256" /tmp/playit.deb
      apt-get -qq update
      apt-get -qq -y install --no-install-recommends /tmp/playit.deb >/dev/null
      rm -f /tmp/playit.deb
    fi
    systemctl enable -q --now playit
    ;;
  new-world)
    cd "$MC"
    systemctl stop minecraft   # saves the world first
    if [ -d world ]; then
      keep="old-worlds/world-$(date +%Y%m%d-%H%M%S)"   # not in backups/, where old copies get deleted
      install -d -o minecraft -g minecraft old-worlds
      mv world "$keep"
      echo "    The old world is kept in $MC/$keep"
    fi
    # The server sets these in the new world when it makes it
    sed -i -e '/^level-seed=/d' -e '/^gamemode=/d' -e '/^hardcore=/d' server.properties
    printf '\ngamemode=survival\nhardcore=false\nlevel-seed=%s\n' "${2:-}" >> server.properties
    systemctl start --no-block minecraft
    ;;
  *) echo "Usage: inside.sh server | playit | new-world [SEED]"; exit 1 ;;
esac
