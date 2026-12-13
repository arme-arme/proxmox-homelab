#!/usr/bin/python3
"""Makes homelab-curseforge.zip. Players import it in the CurseForge app,
which then downloads exactly the mods the server uses."""
import json
import os
import zipfile

VERSION = "4"
here = os.path.dirname(os.path.abspath(__file__))


def load(name):
    with open(os.path.join(here, name), encoding="utf-8") as f:
        return json.load(f)


lock, found = load("mods.lock.json"), load("curseforge.lock.json")
wanted = {m["file"] for m in lock["mods"] if m["side"] != "server"}
if {x["file"] for x in found["files"]} | set(found["bundled"]) != wanted:
    raise SystemExit("curseforge.lock.json is out of date: run  node lock-curseforge.js")
manifest = {
    "minecraft": {"version": lock["game"], "modLoaders": [{"id": "%s-%s" % (lock["loader"], lock["loader_version"]), "primary": True}]},
    "manifestType": "minecraftModpack", "manifestVersion": 1, "name": "Home Lab Minecraft", "version": VERSION, "author": "Home Lab",
    "files": [{"projectID": x["projectID"], "fileID": x["fileID"], "required": True} for x in found["files"]],
    "overrides": "overrides",
}
with zipfile.ZipFile(os.path.join(here, "homelab-curseforge.zip"), "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("manifest.json", json.dumps(manifest, indent=2))
    base = os.path.join(here, "pack")  # settings and mods that go in as files
    for folder, _, names in sorted(os.walk(base)):
        for name in sorted(names):
            path = os.path.join(folder, name)
            z.write(path, os.path.relpath(path, base).replace(os.sep, "/"))
print("homelab-curseforge.zip: %d mods for players" % len(wanted))
