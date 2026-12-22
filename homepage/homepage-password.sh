#!/bin/bash
# Turns on Homepage's own password login. Run on the Proxmox host as root:
#   bash homepage-password.sh check   look only, change nothing
#   bash homepage-password.sh on      ask for a password and turn the login on
#   bash homepage-password.sh off     go back to how it was
# "on" checks the result itself and goes back if the page is not protected.
set -euo pipefail
umask 077

CT=${CT:-101}
URL=${URL:-http://192.0.2.12:3000}
WATCH=${WATCH:-/etc/homelab-watch.json}
KEEP=${KEEP:-/root/homepage-login}          # what "off" needs to undo the change

die() { echo "STOPPED: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run this as root on the Proxmox host."
case "$URL" in *//192[.]0[.]2[.]*) die "URL is still an example address. Run use-my-addresses.sh first." ;; esac
case "${1:-}" in check|on|off) ;; *) die "use: bash homepage-password.sh check | on | off" ;; esac

# ---------- the part that runs inside the Homepage container ----------
inner() {
cat <<'INNER'
set -eu
umask 077
OLD=homepage-before-login
NEW=homepage-login-new
stop() { echo "STOPPED: $*" >&2; exit 1; }
command -v docker >/dev/null || stop "there is no Docker in this container."
exists() { docker container inspect "$1" >/dev/null 2>&1; }

undo() { # the old container was only stopped and renamed, so going back is quick
  if exists "$NEW"; then docker rm -f "$NEW" >/dev/null; fi
  if exists "$OLD"; then
    if exists homepage; then docker rm -f homepage >/dev/null; fi
    docker rename "$OLD" homepage
  fi
  docker start homepage >/dev/null
}
if [ "$1" = off ]; then
  exists "$OLD" || stop "there is no older Homepage to go back to, so the login is not on."
  undo
  exit 0
fi

exists homepage || stop "there is no Docker container called homepage."
get() { docker inspect -f "$1" homepage; }
[ "$(get '{{.State.Running}}')" = true ] || stop "Homepage is not running."
if get '{{range .Config.Env}}{{println .}}{{end}}' | grep -q '^HOMEPAGE_AUTH_ENABLED=true$'; then ON=yes; else ON=no; fi
IMAGE=$(get '{{.Config.Image}}')

if [ "$1" = check ]; then
  echo "Homepage image:     $IMAGE"
  echo "Login on right now: $ON"
  echo "Running containers: $(docker ps --format '{{.Names}}' | tr '\n' ' ')"
fi
[ "$1" = on ] || [ "$ON" = no ] || exit 0
[ "$ON" = no ] || stop "the login is on already. For a new password run off first, then on."
! exists "$OLD" || stop "$OLD exists already. Nothing was changed."
[ -z "$(get '{{index .Config.Labels "com.docker.compose.project"}}')" ] || stop "Docker Compose manages this Homepage."
[ "$(get '{{.Image}}')" = "$(docker image inspect -f '{{.Id}}' "$IMAGE")" ] ||
  stop "a different Homepage version was downloaded but is not running yet."
if exists "$NEW"; then docker rm -f "$NEW" >/dev/null; fi

# Build a copy with the same settings plus the login. It is not started yet.
ENVFILE=$(mktemp)
trap 'rm -f "$ENVFILE"' EXIT
get '{{range .Config.Env}}{{println .}}{{end}}' | grep '^HOMEPAGE_ALLOWED_HOSTS=' > "$ENVFILE" || stop "HOMEPAGE_ALLOWED_HOSTS is not set."
if [ "$1" = on ]; then [ ! -t 0 ] || stop "the password would show on the screen. Nothing was changed."; IFS= read -r PASS; else PASS=only-for-the-check; fi
printf 'HOMEPAGE_AUTH_ENABLED=true\nHOMEPAGE_EXTERNAL_URL=%s\nHOMEPAGE_AUTH_SECRET=%s\nHOMEPAGE_AUTH_PASSWORD=%s\n' \
  "$2" "$(head -c 32 /dev/urandom | base64 | tr -d '\n')" "$PASS" >> "$ENVFILE"
set -- "$1"
MODE=$1; shift
for bind in $(get '{{range .HostConfig.Binds}}{{println .}}{{end}}'); do set -- "$@" -v "$bind"; done
docker create --name "$NEW" --restart unless-stopped -p 3000:3000 --env-file "$ENVFILE" "$@" "$IMAGE" >/dev/null ||
  { docker rm -f "$NEW" >/dev/null 2>&1 || true; stop "could not make the copy. Homepage was not changed."; }

# The copy must match the running one in everything except the login.
# Two things may differ and mean the same: the order of the mounts, and OomKillDisable null or false (both: not disabled).
host() {
  docker inspect -f '{{range .HostConfig.Binds}}{{println "MOUNT" .}}{{end}}' "$1" | sort
  docker inspect -f '{{json .HostConfig}}' "$1" |
    sed 's/"ConsoleSize":\[[0-9,]*\],*//; s/"Binds":\[[^]]*\],*//; s/"OomKillDisable":null/"OomKillDisable":false/' | tr ',' '\n'
}
rest() {
  docker inspect -f '{{json .Config.User}} {{json .Config.Entrypoint}} {{json .Config.Cmd}} {{json .Config.WorkingDir}} {{json .Config.Labels}} {{json .Config.Healthcheck}}' "$1"
  docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$1" | grep -v '^HOMEPAGE_AUTH_\|^HOMEPAGE_EXTERNAL_URL=' | sort
}
SAME=yes
if [ "$(host homepage)" != "$(host "$NEW")" ]; then
  SAME=no
  echo "Different Docker settings (running, then copy):" >&2
  A=$(mktemp); B=$(mktemp); host homepage > "$A"; host "$NEW" > "$B"
  diff "$A" "$B" >&2 || true
  rm -f "$A" "$B"
fi
if [ "$(rest homepage)" != "$(rest "$NEW")" ]; then SAME=no; echo "Different start settings (values not shown)." >&2; fi
if [ "$SAME" != yes ] || [ "$MODE" = check ]; then docker rm "$NEW" >/dev/null; fi
[ "$SAME" = yes ] || stop "the copy is not the same as your Homepage, so it was removed. Homepage was not changed."
if [ "$MODE" = check ]; then echo "The copy with a login matches your Homepage in everything else."; exit 0; fi

if docker stop homepage >/dev/null && docker rename homepage "$OLD" && docker rename "$NEW" homepage && docker start homepage >/dev/null
then :; else echo "That failed, going back." >&2; undo; exit 1; fi
INNER
}
mkdir -p "$KEEP"
inner > "$KEEP/inside.sh"
pct push "$CT" "$KEEP/inside.sh" /root/homepage-password-inside.sh --perms 700
inside() { pct exec "$CT" -- sh /root/homepage-password-inside.sh "$@"; }

code() { curl -s -o /dev/null -m 8 -w '%{http_code}' "$URL$1" || true; }
wait_up() { for _ in $(seq 45); do [ "$(code /api/healthcheck)" = 200 ] && return 0; sleep 2; done; return 1; }

# homelab-watch reads the list of Docker containers from Homepage without a login.
# That stops working, and would send a false alarm, so this one check is paused.
watch_pause() {
  [ -f "$WATCH" ] || return 0
  if python3 - "$WATCH" "$KEEP/homelab-watch.json" <<'PY'
import json, os, shutil, sys
path, keep = sys.argv[1:]
cfg = json.load(open(path))
gone = [c["id"] for c in cfg["checks"] if c["type"] == "docker"]
if not gone:
    sys.exit(3)
left = [c for c in cfg["checks"] if c["id"] not in gone]
if any(c.get("needs") in gone for c in left):
    sys.exit("another check needs the Docker check")
shutil.copy2(path, keep)
cfg["checks"] = left
info = os.stat(path)
with open(path + ".new", "w") as f:
    json.dump(cfg, f, indent=2, ensure_ascii=False)
os.chmod(path + ".new", info.st_mode & 0o777)
os.chown(path + ".new", info.st_uid, info.st_gid)
os.replace(path + ".new", path)
PY
  then systemctl restart homelab-watch
  else [ $? = 3 ] || return 1; fi
}
watch_back() {
  [ -f "$KEEP/homelab-watch.json" ] || return 0
  cp -p "$KEEP/homelab-watch.json" "$WATCH"
  rm "$KEEP/homelab-watch.json"
  systemctl restart homelab-watch
}
go_back() {
  inside off || return 1
  wait_up || return 1
  watch_back
}

case "$1" in
  check)
    inside check "$URL"
    echo "Without a login, the page answers: $(code /) (200 = open, 307 = asks for the password)"
    ;;
  on)
    [ "$(code /)" != 307 ] || die "the login is on already. For a new password run off first, then on."
    inside check "$URL"
    echo
    echo "Choose the Homepage password. You will not see it while you type."
    IFS= read -rsp "New password (12 characters or more): " P1; echo
    IFS= read -rsp "The same password again: " P2; echo
    case "$P1" in *[![:print:]]*) die "please use only normal keyboard characters. Nothing was changed." ;; esac
    [ "$P1" = "$P2" ] || die "the two passwords are different. Nothing was changed."
    [ "${#P1}" -ge 12 ] || die "that is shorter than 12 characters. Nothing was changed."
    watch_pause || die "could not change the homelab-watch settings. Homepage was not changed."
    # No part of this may be a terminal, or pct could show the password on the screen.
    if ! printf '%s\n' "$P1" | inside on "$URL" 2>&1 | cat; then watch_back; die "Homepage is as it was before."; fi
    unset P1 P2
    echo "Waiting for Homepage..."
    ok=yes
    wait_up || ok="Homepage did not come back"
    [ "$(code /)" = 307 ] || ok="the page opens without a password"
    [ "$(code /api/services)" = 307 ] || ok="the data behind the page opens without a password"
    if [ "$ok" != yes ]; then
      echo "Problem: $ok. Going back..."
      go_back || die "going back failed too. Run: bash homepage-password.sh off"
      die "Homepage is as it was before."
    fi
    echo "DONE. $URL now asks for the password."
    echo "Your old Homepage is kept, stopped, as homepage-before-login."
    ;;
  off)
    go_back || die "Homepage did not come back. Look at: pct exec $CT -- docker ps -a"
    echo "DONE. The login is off, and $URL is open again."
    ;;
esac
