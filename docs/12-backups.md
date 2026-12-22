# Minecraft backups

[Back to overview](../README.md)

## Goal

The world and its backups were on the same old SSD. I wanted automatic backups on another disk, without my friends and me losing anything while we play.

## Who did what

| Me | AI assistant (Claude Code) |
|---|---|
| Set up the backup job in Proxmox: every 3 hours, on the external SSD | Explained what each backup mode does to players |
| Chose how many backups are kept | Pointed out that the old default only covered 9 hours |
| Asked what happens to players during a backup, and came up with the chat warnings | Wrote the script that sends them, and tested it |
| Installed the script on the server | Wrote this page |

> **Paused since December 2026:** I'm not playing at the moment, so the job is switched off in Proxmox and the backups that exist are kept. It has to be switched on again before the next game under **Datacenter → Backup**. This page describes how it works when it is on.

## The backup job

| Setting | Value | Why |
|---|---|---|
| Schedule | Every 3 hours | About 3 hours of play can be lost at most |
| What | The whole container | World, mods and settings together |
| Where | The [external SSD](09-network-storage.md) | A broken internal disk doesn't take the backups with it |
| Mode | Snapshot | The server stays on |
| Kept | Newest 8, then 8 hourly, 7 daily, 4 weekly and 2 monthly | Recent mistakes and old ones can both be undone |

The server also still saves its world before every start, as described in [Minecraft server](08-minecraft-server.md).

## Warning the players

My idea was to warn everybody, so nobody is moving items or fighting at that moment:

| When | Message in the chat |
|---|---|
| 5 minutes before | The server makes a backup in 5 minutes. You can keep playing, but it may lag for a moment. |
| 1 minute and 30 seconds before | Please close chests and machines, and stay somewhere safe. |
| At the start | Backup starting now. |
| At the end | Backup finished. Have fun! |

**How it works:** Proxmox can run a script before and after a backup job. [This one](../minecraft/backup-notice.sh) sends the warnings, waits, and then tells Minecraft to save everything. So the warnings belong to the real backup and not to a second timer that could drift apart from it.

- If nobody is playing, the backup starts right away.
- If the script has a problem, the backup still runs.
- If the backup fails, the chat says so.

**A trap along the way:** Proxmox starts such scripts with an empty environment, so they can't even find normal commands. That was visible in the Proxmox source code, and the script sets its own path because of it.

## Testing

| Test | Result |
|---|---|
| Warnings while playing, with nobody online, with everybody leaving, with a busy server and with the server off, using made-up commands | Passed |
| Test message on the real server | Accepted by the server |
| First backup on the external SSD | About 0.7 GB |
| Restoring the Minecraft server from a backup, done by me | Worked |

**Not tested yet:** the full series of warnings before a real backup.

## Limits

- **A backup only counts once it has been restored.** I've restored the Minecraft server once, and should repeat it now and then.
- **Only Minecraft is backed up automatically.** The other containers aren't yet.
- **Both disks are in the same room.** This protects against a broken disk, not against fire or theft.
