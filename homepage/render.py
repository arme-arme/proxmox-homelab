#!/usr/bin/python3
"""Fills in the config templates.  Usage: render.py CONFIG_DIR OUT_DIR < facts.json
Adds one card per disk, VM, LXC and Docker container found on the server."""
import json
import os
import re
import sys

PVE = "https://192.168.0.19:8006"
WATCH = "http://192.168.0.19:9105"


def q(value):
    return json.dumps(str(value), ensure_ascii=False)  # a JSON string is also valid YAML


def quick_disk_cards(f):
    """The short version for the first tab: without the list of details."""
    return disk_cards(f, short=True)


def disk_cards(f, short=False):
    lines = []
    for d in f["disks"]:
        url = "%s/disk/%s.json" % (WATCH, d["id"])
        lines += ["- %s:" % q(d["name"]),
                  "    icon: mdi-harddisk",
                  "    description: " + q(d["about"]),
                  "    siteMonitor: " + q("%s/check/disk-%s" % (WATCH, d["id"])),
                  "    widgets:",
                  "      - type: customapi",
                  "        url: " + q(url),
                  "        refreshInterval: 5000",
                  "        mappings:",
                  "          - field: state",
                  "            label: State",
                  "          - field: temp",
                  "            label: Temperature",
                  "          - field: reading",
                  "            label: Reading now",
                  "            format: float",
                  "            suffix: MB/s",
                  "          - field: writing",
                  "            label: Writing now",
                  "            format: float",
                  "            suffix: MB/s"]
        if short:
            lines.append("")
            continue
        lines += ["      - type: customapi",
                  "        url: " + q(url),
                  "        refreshInterval: 30000",
                  "        display: dynamic-list",
                  "        mappings:",
                  "          items: details",
                  "          name: name",
                  "          label: note", ""]
    return lines


def guest_cards(f):
    lines = []
    for g in sorted(f["guests"], key=lambda g: g["vmid"]):
        if g.get("template") or g["vmid"] == (f.get("minecraft") or {}).get("id"):  # Minecraft has its own section
            continue
        kind = "LXC" if g["type"] == "lxc" else "VM"
        lines += ["- %s:" % q(g.get("name") or g["vmid"]),
                  "    icon: " + ("mdi-cube-outline" if kind == "LXC" else "mdi-monitor"),
                  "    href: " + q("%s/#v1:0:=%s%%2F%s" % (PVE, g["type"], g["vmid"])),
                  "    description: " + q("%s %s" % (kind, g["vmid"])),
                  "    proxmoxNode: " + q(g["node"]),
                  "    proxmoxVMID: %d" % g["vmid"],
                  "    proxmoxType: " + g["type"],
                  "    showStats: true", ""]
    return lines


def docker_cards(f):
    lines = []
    for name in sorted(f["containers"]):
        lines += ["- %s:" % q(name), "    icon: mdi-docker", "    description: Docker container",
                  "    server: my-docker", "    container: " + q(name), "    showStats: true", ""]
    return lines


def put_cards(text, mark, lines):
    line = "    # %s\n" % mark
    if text.count(line) != 1:
        raise SystemExit("template is missing " + mark)
    return text.replace(line, "".join(("    " + x).rstrip() + "\n" for x in lines))


def minecraft(text, mc):
    """Fills in the Minecraft tab, or leaves it out when there is no such server."""
    if mc:
        if not mc.get("address"):
            text = re.sub(r"^ *# FRIENDS-BEGIN\n.*?^ *# FRIENDS-END\n", "", text, flags=re.S | re.M)
        return text.replace("@@MC_ID@@", str(mc["id"])).replace("@@MC_IP@@", mc["ip"]).replace("@@MC_ADDRESS@@", mc.get("address", ""))
    return re.sub(r"(?:^\n)?^ *# MINECRAFT-BEGIN\n.*?^ *# MINECRAFT-END\n", "", text, flags=re.S | re.M)


def main():
    src, out = sys.argv[1:3]
    f = json.load(sys.stdin)
    for name in sorted(os.listdir(src)):
        with open(os.path.join(src, name), encoding="utf-8") as h:
            text = h.read()
        if name == "services.yaml":
            if not f["adguard_user"]:
                start = text.index("        # ADGUARD-WIDGET-BEGIN")
                end = text.index("ADGUARD-WIDGET-END\n") + len("ADGUARD-WIDGET-END\n")
                text = text[:start] + text[end:]
            for mark, cards in (("QUICK-DISK-CARDS", quick_disk_cards), ("DISK-CARDS", disk_cards), ("GUEST-CARDS", guest_cards), ("DOCKER-CARDS", docker_cards)):
                text = put_cards(text, mark, cards(f))
        text = minecraft(text, f.get("minecraft"))
        for key, value in (("PVE_NODE", f["node"]), ("ADGUARD_USER", f["adguard_user"]),
                           ("ADGUARD_PASS", f["adguard_pass"]), ("PVE_SECRET", f["secret"])):
            text = text.replace("'@@%s@@'" % key, q(value))
            if key.startswith("PVE"):
                text = text.replace("@@%s@@" % key, value)
        with open(os.path.join(out, name), "w", encoding="utf-8", newline="\n") as h:
            h.write(text)


if __name__ == "__main__":
    main()
