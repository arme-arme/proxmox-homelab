#!/usr/bin/python3
"""Makes homelab.mrpack (Modrinth App) and homelab-curseforge.zip (CurseForge app). Players open one of them in the app,
which then downloads exactly the mods the server uses."""
import json
import os
import zipfile

here = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(here, "mods.lock.json"), encoding="utf-8") as f:
    lock = json.load(f)
index = {
    "formatVersion": 1, "game": "minecraft", "versionId": "1", "name": "Home Lab Minecraft",
    "summary": "The mods for the home lab server",
    "files": [{"path": "mods/" + m["file"], "hashes": {"sha1": m["sha1"], "sha512": m["sha512"]},
               "env": {"client": "required", "server": "unsupported" if m["side"] == "client" else "required"},
               "downloads": [m["url"]], "fileSize": m["size"]} for m in lock["mods"] if m["side"] != "server"],
    "dependencies": {"minecraft": lock["game"], lock["loader"]: lock["loader_version"]},
}
out = os.path.join(here, "homelab.mrpack")
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("modrinth.index.json", json.dumps(index, indent=2))
print("homelab.mrpack: %d mods for players" % len(index["files"]))

# The same pack for the CurseForge app
with open(os.path.join(here, "curseforge.lock.json"), encoding="utf-8") as f:
    files = json.load(f)
wanted = {m["file"] for m in lock["mods"] if m["side"] != "server"}
if {x["file"] for x in files} != wanted:
    raise SystemExit("curseforge.lock.json is out of date: run  node lock-curseforge.js")
manifest = {
    "minecraft": {"version": lock["game"], "modLoaders": [{"id": "%s-%s" % (lock["loader"], lock["loader_version"]), "primary": True}]},
    "manifestType": "minecraftModpack", "manifestVersion": 1, "name": "Home Lab Minecraft", "version": "1", "author": "Home Lab",
    "files": [{"projectID": x["projectID"], "fileID": x["fileID"], "required": True} for x in files],
    "overrides": "overrides",
}
with zipfile.ZipFile(os.path.join(here, "homelab-curseforge.zip"), "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("manifest.json", json.dumps(manifest, indent=2))
    z.writestr("overrides/", "")
print("homelab-curseforge.zip: %d mods for players" % len(files))
