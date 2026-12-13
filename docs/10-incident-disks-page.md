# Incident: one USB adapter froze the Proxmox page

[Back to overview](../README.md)

| | |
|---|---|
| **Date** | 13–14 December 2026 |
| **Affected** | The Disks page in Proxmox, several dashboard cards, the external SSD |
| **Symptom** | The Disks page loaded forever. Dashboard cards showed `API Error: HTTP Error` |
| **Cause** | The SSD's USB adapter froze, most likely because of a disk health (SMART) query |
| **Fix** | Unplugged the adapter, checked the file system and moved the SSD to another adapter |
| **Damage** | One backup failed. The file system repaired itself from its journal |

## Summary

I opened the Disks page in Proxmox, and it never finished loading. Soon the dashboard showed errors too. It looked like a network or Proxmox problem, but both were fine. One cheap USB adapter had stopped answering, and every Proxmox process that needed it was waiting for it.

Minecraft, AdGuard and the dashboard itself kept running the whole time.

## Who did what

| Me | AI assistant (Claude Code) |
|---|---|
| Noticed the fault, described both symptoms and linked them to the newly connected SSD | Narrowed it down from my PC and read the server's logs |
| Ran the check and the repair on the server | Wrote the check, the repair script and this page |
| Suggested replacing the adapter, and swapped it | Adapted the repair to work with any adapter and checked the result |

## Investigation

### 1. Is it the network?

My [first incident](02-incident-tcp-timeout.md) was a network fault, so this was checked first. All five machines answered ping, and the Proxmox page itself loaded in 0.04 seconds. The network was fine.

### 2. What works and what doesn't

| Request | Result |
|---|---|
| Proxmox web page | Loads at once |
| List of containers | Works |
| SSD health, storage, numbers of each container | Error 596 after exactly 30 seconds |
| Minecraft and its statistics | Work |

The web page and the container list come from one Proxmox service, `pveproxy`. Everything that failed is passed on to a second one, `pvedaemon`. So `pvedaemon` was running, but not answering.

### 3. What is it waiting for?

A [script that only reads](../file-server/check.sh) collected the answer. It uses the kernel's own lists and never touches the disks, so it can't get stuck on them itself.

`pvedaemon` has three workers, and each had started a `pvs` command that was stuck in state `D`. That means waiting for a disk, and such a process can't be ended, not even with `kill -9`.

```mermaid
flowchart LR
    Page[Disks page] --> W[pvedaemon: 3 workers]
    Dash[Dashboard] --> W
    W --> Tools[smartctl and pvs]
    Tools --> A[USB adapter: frozen]
    A --> SSD[External SSD]
```

### 4. When did it start?

| Time | What happened |
|---|---|
| 23:37:04 | Proxmox starts `smartctl` to ask for the SSD's health |
| 23:37:04 | The kernel logs `reset high-speed USB device` for the adapter |
| 23:37:34 | A Minecraft backup starts writing to the same SSD |
| 23:41:12 | The first read gives up after 180 seconds |
| 23:44:33 | A write fails, and ext4 stops its journal to protect the files |

The query and the reset happened in the same second. The adapter's chip, a JMicron JM20329 (`152d:2329`), also has an [old bug report](https://launchpad.net/bugs/387161) about USB resets caused by health queries.

**How sure is it?** The timing and the bug report fit, but the fault wasn't repeated on purpose. This adapter had also [dropped its connection before](09-network-storage.md), so it may simply have been unreliable.

## Fix

A [repair script](../file-server/repair.sh) does these steps in order:

1. Tell `smartctl` to leave this chip alone
2. Wait until the adapter is unplugged, and until the stuck processes have ended
3. Stop the file server, disconnect the file system and restart `pvedaemon`
4. Wait for the SSD on its new adapter
5. Check the file system, doing only the repairs that are always safe
6. Load the disk list three times, then write and compare 500 MB
7. Start the file server again

Step 1 is one entry in `/etc/smart_drivedb.h`. With the last field empty, `smartctl` refuses before it sends anything to the adapter:

```c
{ "USB: ; JMicron JM20329", "0x152d:0x2329", "", "", "" },
```

The internal Proxmox disk is still checked as before.

## A mistake in the repair script

The first version stopped right away and said the new rule didn't work. The rule was fine, but the check was wrong: `smartctl -P showall` uses its exit code for the **number of matches**. It returned 2 for "two entries found", and my script read that as an error.

The tests with made-up commands had missed it, because the fake `smartctl` always returned 0. The next round used one that returns 2, like the real one.

## Result

The SSD now uses an adapter with a JMicron JMS578 chip (`152d:0578`).

| Test | Result |
|---|---|
| File system check | Journal recovered, no other errors |
| Loading the disk list three times | 2 to 3 seconds each |
| Writing 500 MB and reading it back | Identical, no USB errors |
| The dashboard cards that had failed | All work, in under 0.2 seconds |
| First Minecraft backup through the new adapter | Saved, about 0.7 GB |

**Not tested yet:** how the adapter holds up over weeks. Both disks now have their own [health card and alerts](11-disk-health.md).

## What I learned

- **An error can show up far from its cause.** A dashboard card failed because of a USB plug.
- **Compare what works with what doesn't.** That pointed to one Proxmox service before anyone logged in to the server.
- **Reading isn't always harmless.** A question about a disk's health was probably enough to freeze it.
- **A folder that still opens doesn't prove that the disk behind it works.** The network drive still answered while the SSD was already failing.
- **Test with realistic stand-ins.** A fake command that always succeeds hides real mistakes.
