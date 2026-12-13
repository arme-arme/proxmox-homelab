#!/usr/bin/python3
"""Makes the mods folder match mods.lock.json.  Usage: get-mods.py LOCKFILE MODS_DIR
Every file is checked against its checksum. Mods you added by hand are left alone."""
import hashlib
import json
import os
import sys
import urllib.request


def digest(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha512").hexdigest()


def main():
    lock, folder = sys.argv[1:3]
    with open(lock, encoding="utf-8") as f:
        wanted = {m["file"]: m for m in json.load(f)["mods"] if m["side"] != "client"}
    os.makedirs(folder, exist_ok=True)
    record = os.path.join(folder, ".managed.json")
    old = json.load(open(record)) if os.path.exists(record) else []
    for name, m in wanted.items():
        path = os.path.join(folder, name)
        if os.path.exists(path) and digest(path) == m["sha512"]:
            continue
        req = urllib.request.Request(m["url"], headers={"User-Agent": "homelab-minecraft-setup"})
        with urllib.request.urlopen(req, timeout=60) as r, open(path + ".part", "wb") as out:
            while chunk := r.read(1 << 16):
                out.write(chunk)
        if digest(path + ".part") != m["sha512"]:
            os.remove(path + ".part")
            raise SystemExit("wrong checksum, not installed: " + name)
        os.replace(path + ".part", path)
        print("  + " + name)
    for name in set(old) - set(wanted):
        if os.path.exists(os.path.join(folder, name)):
            os.remove(os.path.join(folder, name))
            print("  - " + name)
    with open(record, "w") as f:
        json.dump(sorted(wanted), f)
    print("  %d mods ready" % len(wanted))


if __name__ == "__main__":
    main()
