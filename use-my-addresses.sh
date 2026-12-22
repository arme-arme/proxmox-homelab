#!/bin/bash
# The files here use example addresses (192.0.2.x). This makes a copy with your own:
#   bash use-my-addresses.sh
# The first run writes my-addresses.conf. Fill it in and run this again. The copy is in the
# folder "ready". Neither of the two is ever uploaded, because .gitignore lists them.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
die() { echo "STOPPED: $*" >&2; exit 1; }

if [ ! -f my-addresses.conf ]; then
  printf '%s\n' '# The addresses in your home network' ROUTER= PROXMOX= ADGUARD= HOMEPAGE= > my-addresses.conf
  echo "Fill in my-addresses.conf, then run this again."
  exit 0
fi

edit=() net=""
for pair in PROXMOX:10 ROUTER:1 ADGUARD:11 HOMEPAGE:12; do
  name=${pair%:*}
  ip=$(sed -n "s/^$name=//p" my-addresses.conf | tr -d ' "\r')
  [[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || die "$name in my-addresses.conf is not an address like 192.0.2.10."
  net=${net:-${ip%.*}}
  [ "${ip%.*}" = "$net" ] || die "$name is in another network than PROXMOX. These files expect one home network."
  edit+=(-e "s/192\.0\.2\.${pair#*:}\b/$ip/g")
done
edit+=(-e "s/192\.0\.2\./$net./g")   # what is left: the network itself, and tests

rm -rf ready
mkdir ready
cp -R homepage minecraft file-server ready/
grep -rlIZ '192\.0\.2\.' ready | xargs -0 sed -i "${edit[@]}"
echo "DONE. Copy the folders in \"ready\" to the server instead of the ones here."
