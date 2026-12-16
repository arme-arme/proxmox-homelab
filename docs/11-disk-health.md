# Disk health

[Back to overview](../README.md)

## Goal

After [one USB adapter froze parts of Proxmox](10-incident-disks-page.md), I wanted to see at a glance whether I can trust my disks. I asked for a card for each SSD with:

- a clear state: healthy, don't use, or not working
- every error, not just a summary
- the temperature
- the read and write speed

![The Health tab of the dashboard, with the cards for the main and the external SSD](images/disks.jpg)

## Who did what

| Me | AI assistant (Claude Code) |
|---|---|
| Decided what the cards must show, and which states I need | Wrote the checker, the rules behind the states and the tests |
| Connected and replaced the hardware, and installed the checker on the server | Read the result after the installation and checked the values |
| Asked where every number comes from, so I can explain it | Wrote this page |

## Where the numbers come from

| What | Source | How often |
|---|---|---|
| Errors, temperature, life left, hours in use | SMART, the disk's own health log, read with `smartctl` | Every 10 minutes |
| Current read and write speed | The kernel's counters in `/proc/diskstats` | Every 5 seconds |
| Tested speed | Writing 256 MB and reading it back | Once a day, between 4:00 and 6:00 |
| Dropped connections, failed reads and writes | The kernel log | Every minute |
| Connected and writable | The list of mounted file systems | Every minute |

```mermaid
flowchart LR
    Main[Main SSD] --> C1[Checker for the main SSD]
    Ext[External SSD] --> C2[Checker for the external SSD]
    C1 --> Watch[homelab-watch]
    C2 --> Watch
    Watch --> Page[Dashboard]
    Watch --> Phone[Phone alert]
```

## What the states mean

SMART only says "passed" or "failed". My main SSD says "passed", although it has recorded 79 failed reads. So the checker uses its own rules:

| State | When |
|---|---|
| 🟢 Healthy | No problems found |
| 🟡 Be careful | Old errors, a few new ones, 60 °C or more, or a dropped connection |
| 🔴 Don't use | The disk reports a failure, many new errors, a damaged file system, worn out, or 70 °C or more |
| ⚫ Not working | Not connected, not answering, or read-only |

The last two send a message to my phone. The limits are our own choice, not an official standard.

**New errors matter more than old ones.** The checker remembers every counter and lists what was added in the last 30 days.

## Lessons from the frozen adapter

A health question probably froze the old adapter, and this checker asks the same kind of question every 10 minutes. So it's built to survive that:

- **Every disk has its own process.** A frozen disk can't hide the other one.
- **Silence counts as a fault.** Without fresh news for 4 minutes, the card says "Not working".
- **It never asks a bad adapter twice.** Before each question to a USB disk, it saves a note, and removes it once the disk has answered. If everything freezes, the note is still there after a restart.

## Result

| | Main SSD | External SSD |
|---|---|---|
| State | 🟡 Be careful | 🟢 Healthy |
| Reason | Old errors, no new ones | No problems found |
| Temperature | 46 °C | 38 °C |
| Hours in use | 9,572 | 197 |
| Reading, tested | 497 MB/s | 41 MB/s |
| Writing, tested | 373 MB/s | 39 MB/s |

The external SSD is slower because the laptop only has USB 2.0.

## Testing

[18 automated tests](../homepage/tests/test_disk.py) cover healthy, dying, hot, worn out, missing, read-only and frozen disks, and the alerts. One of them uses the real values of my main SSD.

**On the real server:** both cards show live values, and all checks report OK.

**Not tested yet:** a real alert from a failing or unplugged disk.

## Limits

- **SMART isn't a promise.** A disk can fail without any warning.
- **Makers count in their own way.** My main SSD reports "57344 (0 9)" replaced blocks, which is probably several numbers packed into one. The card shows such values as they are.
- **Some values stay unexplained.** The external SSD reports several counters without a known name, and the card leaves those out.
- **The checker runs as root,** because reading a disk's health needs it. It has no network access, and the part that answers the dashboard still runs without admin rights.
