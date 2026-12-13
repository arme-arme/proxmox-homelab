#!/bin/bash
# Runs inside the file server container, started by setup.sh
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8 PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
apt-get -qq update
apt-get -qq -y full-upgrade >/dev/null
apt-get -qq -y install --no-install-recommends samba unattended-upgrades >/dev/null
printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' > /etc/apt/apt.conf.d/20auto-upgrades
id files >/dev/null 2>&1 || useradd --uid 1000 --no-create-home --shell /usr/sbin/nologin files
install -m 644 /root/smb.conf /etc/samba/smb.conf
testparm -s /etc/samba/smb.conf >/dev/null 2>&1 || { echo "The share settings are wrong."; exit 1; }
systemctl disable -q --now nmbd 2>/dev/null || true
systemctl enable -q smbd
systemctl restart smbd
