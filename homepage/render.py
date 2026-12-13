#!/usr/bin/python3
"""Fills in the config templates.  Usage: render.py CONFIG_DIR OUT_DIR < facts.json
Adds one card per SSD, VM, LXC and Docker container found on the server."""
import json
import os
import re
import sys

PVE = "https://192.168.0.19:8006"
# SMART number: (label, which value to show, unit)
SSD_VALUES = {"232": ("Spare", "normalized", "%"), "187": ("Errors", "raw", None), "9": ("Hours on", "raw", None)}


def q(value):
    return json.dumps(str(value), ensure_ascii=False)  # a JSON string is also valid YAML


def ssd_cards(f):
    lines = []
    for d in f["disks"]:
        label = "SSD" if d["type"] == "ssd" else "Disk"
        lines += ["- %s:" % q(label if len(f["disks"]) == 1 else "%s %s" % (label, d["path"])),
                  "    icon: mdi-harddisk",
                  "    description: " + q("%s, %d GB" % (d["path"], round(d["size"] / 1e9))),
                  "    widget:",
                  "      type: customapi",
                  "      url: " + q("%s/api2/json/nodes/%s/disks/smart?disk=%s" % (PVE, f["node"], d["path"])),
                  "      headers:",
                  "        Authorization: " + q("PVEAPIToken=homepage@pve!dashboard=" + f["secret"]),
                  "      refreshInterval: 600000",
                  "      mappings:",
                  "        - field: data.health",
                  "          label: Health"]
        ids = [str(a.get("id", "")).strip() for a in d["attributes"]]
        for number, (text, which, unit) in SSD_VALUES.items():
            if number in ids:
                lines += ["        - field: data.attributes.%d.%s" % (ids.index(number), which),
                          "          label: " + text, "          format: number"]
                if unit:
                    lines.append("          suffix: " + q(unit))
        lines.append("")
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
        lines += ["- %s:" % q(name), "    icon: docker.png", "    description: Docker container",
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
            for mark, cards in (("SSD-CARDS", ssd_cards), ("GUEST-CARDS", guest_cards), ("DOCKER-CARDS", docker_cards)):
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
