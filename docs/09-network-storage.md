# Network storage

[Back to overview](../README.md)

## Goal

I had an old 128 GB SSD lying around. I wanted to connect it to the server and use it from Windows like a normal drive, to move files around at home.

## Who did what

| Me | AI assistant (Claude Code) |
|---|---|
| Connected the SSD and tried two adapters, a hub and my main PC | Read the system log and found out that the connection kept dropping |
| Confirmed the erase, ran the setup and chose the password | Wrote the setup script, its safety checks and the connection test |
| Connected the drive in Windows, and later swapped in a third adapter | Found the wrong saved login, tested the drive and wrote this page |

## How it works

```mermaid
flowchart LR
    PC[Main PC: drive Z] --> FS[Container: file server]
    FS --> SSD[External SSD]
    PVE[Proxmox host] --> SSD
```

| Part | Choice | Why |
|---|---|---|
| File server | Samba in its own unprivileged container | A problem there stays apart from the Proxmox host |
| Access | One user with a password, home network only, SMB 3 or newer | No guests and no old, insecure versions |
| File system | ext4, connected by its ID | The disk's name can change after a restart, its ID doesn't |
| SSD missing at startup | Proxmox starts anyway | One USB plug must not stop the whole server |
| Second folder on the SSD | Proxmox backups | [Minecraft is backed up there](12-backups.md) every 3 hours |

## Erasing the right disk

The internal Proxmox disk and the external SSD are both 119.2 GB, and names like `sda` and `sdb` can swap after a restart. Choosing by size or name could have erased the whole server.

The [setup script](../file-server/setup.sh) only accepts a disk that:

- is connected by USB **and** has exactly the right model name
- is the only one that matches
- isn't in use, and isn't part of a storage pool
- passes a connection test

It then shows the disk and only continues after I type `ERASE SPCC`. All of these cases were tested with made-up disks first, including swapped names.

## What went wrong: a connection that kept dropping

| Step | What happened | What it told me |
|---|---|---|
| First adapter | The disk didn't appear. The log showed `device descriptor read/64, error -32` | The laptop noticed something, but couldn't talk to it |
| Same adapter on my main PC | Worked | The SSD and the cable were fine |
| Second adapter | The disk appeared in Proxmox | It looked solved, but wasn't |
| First erase | Stopped halfway: a partition had disappeared | Something was still wrong |
| System log | Repeated `reset high-speed USB device`, commands waiting 180 seconds, then a disconnect | The USB connection itself was dropping |

It would have been easy to just try the erase again. Instead, I used a test that only reads from the disk and counts every connection error in the system log. After plugging the SSD in again, it read 20 GB without a single error, on the same port that had failed before.

**Likely cause:** I first suspected a loose plug or too little power. Later that day the same adapter [froze and took parts of Proxmox with it](10-incident-disks-page.md), so the adapter itself was probably the problem. The SSD now uses a third one, with a JMicron JMS578 chip. The script now refuses to erase on a bad connection, and stops if the connection drops along the way.

## What went wrong: a wrong password that was right

Windows kept saying the password was wrong, even after I had changed it.

**Cause:** Windows had saved the login with my PC's account name, not the file server's user `files`. The message only mentions the password.

**Fix:** delete the saved login and save it again with the right user:

```powershell
cmdkey /delete:SERVER
cmdkey /add:SERVER /user:files /pass
net use Z: \\SERVER\files /persistent:yes
```

## Testing

| Test | Result |
|---|---|
| Reading 20 GB from the SSD | No connection errors, 32 MB per second |
| Writing 300 MB on the server and reading it back | Identical, 29 MB per second |
| 1 GB from Windows to the SSD and back | Identical, 29 and 31 MB per second |
| Opening the folder without logging in | Refused |
| Third adapter: writing 500 MB and reading it back | Identical, no connection errors |

**Not tested yet on the real server:** the `eject` and `reconnect` commands, starting the laptop without the SSD, and how the connection holds up over weeks.

## Using the script

First [put in your own addresses](../README.md#addresses). Then copy the `file-server` folder from `ready` to the Proxmox host, and run what you need:

```bash
bash setup.sh test long   # read 20 GB and count connection errors
bash setup.sh erase       # ERASES the external SSD, after asking
bash setup.sh             # make the file server
bash setup.sh eject       # before unplugging the SSD
bash setup.sh reconnect   # after plugging it back in
```

Two more scripts help when the SSD stops answering:

- [`check.sh`](../file-server/check.sh) shows what is stuck, without touching the disks
- [`repair.sh`](../file-server/repair.sh) frees Proxmox, checks the files and tests the adapter

The model name of the SSD and the IP range are mine, so they need changing anywhere else.

## Limits

- **Speed:** the laptop has USB 2.0, so about 30 MB per second is the most.
- **It isn't a backup by itself.** Files that exist only on this SSD can still be lost with it.
- **The connection has failed before.** Until the third adapter has proven itself, important files stay in a second place too.
