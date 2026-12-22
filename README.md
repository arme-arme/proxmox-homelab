# Proxmox home lab

I turned an old HP EliteBook into a home server, and I'm documenting what I build, what breaks and how I fix it. I'm using it to learn Linux administration, networking and security.

This is my first Proxmox setup, started in December 2026.

## What's running

```mermaid
flowchart LR
    Internet --- Router[Home router]
    Router --- PC[Main PC]
    Router --- PVE[EliteBook: Proxmox VE]
    PVE --- AGH[Container: AdGuard Home]
    PVE --- HP[Container: Homepage]
    PVE --- MC[Container: Minecraft]
    PVE --- FS[Container: File server]
    Friends[Friends] -. Game tunnel .-> MC
    Phone[Phone] -. Tailscale VPN .- PVE
    PC -. DNS queries .-> AGH
    HP -. live numbers .-> AGH
```

| Part | What it does | Details |
|---|---|---|
| Proxmox VE | Runs virtual machines and containers | [Server setup](docs/01-server-setup.md) |
| Tailscale | Reaches the server from outside without opening router ports | [Remote access](docs/03-tailscale.md) |
| AdGuard Home | Filters DNS to block ads and trackers | [DNS filtering](docs/04-adguard-home.md) |
| Temperature alerts | Warns my phone if the server gets too hot | [Alerts](docs/05-temperature-alerts.md) |
| Homepage | One start page with live status and links, in a cozy design I picked | [Dashboard](docs/06-homepage-dashboard.md) |
| Service checks | Tells my phone when a service goes offline or comes back | [Monitoring](docs/07-service-monitoring.md) |
| Minecraft server | A modded game server my friends can join, fenced off from my home network | [Game server](docs/08-minecraft-server.md) |
| Network storage | An external SSD that shows up as a drive in Windows | [File server](docs/09-network-storage.md) |
| Disk health | State, errors, temperature and speed of both SSDs, with phone alerts | [Disk health](docs/11-disk-health.md) |
| Backups | Minecraft goes to a second disk every 3 hours, and players are warned first. Paused while nobody plays | [Backups](docs/12-backups.md) |

**Hardware:** HP EliteBook 2560p, Intel Core i5-2410M, 8 GB RAM. It runs with the lid closed, at 25–46 °C when mostly idle.

![My dashboard: an evening lake background, the title, three tabs, and status cards for Proxmox, AdGuard, the internet, Minecraft and both SSDs](docs/images/homepage.jpg)

## Addresses

All addresses here are examples. `192.0.2.x` is reserved for documentation and works nowhere. To use the scripts, put in your own:

```bash
bash use-my-addresses.sh
```

The first run writes `my-addresses.conf`. After filling it in, a second run makes a copy of the scripts with your addresses in the folder `ready`. Git ignores both, so they can't be uploaded by accident.

## Start here: the incident reports

The most useful thing I learned came from a fault. The Proxmox web page timed out even though ping worked, and the cause was neither the server nor the PC.

**[Read the incident report: ping works, but every TCP connection times out](docs/02-incident-tcp-timeout.md)**

It covers the evidence, the wrong conclusion along the way, the packet capture that found the problem, and the fix.

**[Second incident: one USB adapter froze the Proxmox page](docs/10-incident-disks-page.md)**

A dashboard error that led through two Proxmox services and a stuck process to a cheap adapter.

## Security decisions

| Decision | Why |
|---|---|
| No port forwarding to the server | The Proxmox login page shouldn't be reachable from the internet |
| Tailscale for remote access | Only devices signed in to my private network can connect |
| Two-factor login for Proxmox | A stolen password alone doesn't open the server. How I set it up is in my [dashboard guide](https://github.com/arme-arme/noc-homelab-guide/blob/main/docs/12-protect-the-logins.md) |
| A login on Homepage | The page shows which services I run and how they are doing, which is useful to an attacker |
| AdGuard in its own container | A problem there is kept apart from the Proxmox host, and it can be restored on its own |
| Service checks run without admin rights | A bug in my own script can do less damage |
| Public game server kept away from the home network | Strangers can reach it, so a break-in there must not reach my other devices |
| Read-only Proxmox account for the dashboard | If its key leaks, it can look at the server but not change it |
| Unneeded package sources disabled, updates from official sources | The server gets security updates without a paid subscription |
| Private details left out of this repo | MAC addresses, Tailscale addresses, accounts and router details are removed |

## What I practised

- Installing and updating a Debian-based hypervisor
- IPv4 addressing, DHCP, DNS, ARP and MAC addresses
- Finding a fault layer by layer, and reading packet captures
- Linux services: systemd, logind and firewall rule listings
- Linux containers (LXC)
- VPN-based remote access
- Scheduled jobs with systemd timers
- Service monitoring with alerts, and cutting down false alarms
- Running a service with limited rights in systemd
- API access with a read-only role
- Firewall rules with nftables, for incoming and outgoing traffic
- Publishing a service through a tunnel instead of an open router port
- Pinning software to exact versions and checksums, and testing upgrades before installing them
- Password storage with scrypt, and blocking password guessing
- Tracing a hanging service to the hardware behind it, with process states and kernel logs
- Reading SMART data and judging whether a disk can be trusted
- Planning backups: schedule, how many to keep, and what they don't protect against
- Disks, partitions and file systems in Linux, and sharing them with Windows through Samba

## Next steps

- [x] Confirm the DHCP reservations survive a router restart
- [x] Keep Minecraft backups on a separate disk
- [x] Restore a backup as a test
- [ ] Back up the other containers too
- [ ] Use AdGuard on my phone, at home and away
- [x] Turn on two-factor login for Proxmox
- [ ] Learn the Proxmox firewall and write rules for it
- [x] Put a login on the dashboard
- [x] Get a warning if a service goes offline
- [ ] Get a warning if the whole server goes offline, sent from another device
- [ ] Put a read-only helper between Homepage and Docker
- [ ] Collect logs in one place and set up security alerts

## My part

This is my home lab. I decide what gets built, I run it, and I notice when something is wrong.

- **Planning:** I chose every project here and what it should do, such as which states a disk card needs, how often to back up and when to warn players.
- **Hardware:** I turned the laptop into a server, wired it up, connected the external SSD and tried three USB adapters until one worked properly.
- **Building:** I installed Proxmox, AdGuard Home and Homepage, and set up Tailscale, the router, the game tunnel and phone alerts. I ran the installations on the server and entered every password myself.
- **Operating:** I set up the automatic backups in Proxmox, and manage the Minecraft server, its mods and its players.
- **Troubleshooting:** I spotted most of the faults described here, described what still worked and what didn't, ran the checks and carried out the repairs. Replacing the faulty USB adapter was my suggestion.

## How I used AI

I worked together with an AI assistant, Claude Code. It wrote the scripts, the automated tests, the dashboard theme and these pages, and did most of the detailed analysis, such as the packet captures and kernel logs. Where a page says "I tested", the assistant usually ran the test. Each newer page has a "Who did what" table.

I'm using this project to learn how each part works, and to be able to explain it.
