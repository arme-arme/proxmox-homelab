# DNS filtering with AdGuard Home

[Back to overview](../README.md)

## How it works

Before a device opens a website, it asks a DNS server for the site's address. AdGuard Home answers those questions. For known ad and tracking domains it replies `0.0.0.0`, so the device has nothing to connect to.

## Container

AdGuard runs in its own Linux container (LXC) on Proxmox.

| Setting | Value |
|---|---|
| System | Debian |
| Disk | 8 GB |
| CPU | 1 core |
| Memory | 512 MB |
| Address | `192.168.0.131` |

These are the settings I planned for it. It should also have **Start at boot** turned on, so DNS comes back after a server restart.

## Installation

In the container's console:

```bash
apt update && apt install -y curl
curl -s -S -L https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/master/scripts/install.sh | sh -s -- -v
```

The setup page opens on port 3000. After setup, the dashboard uses port 80 and DNS uses port 53.

**A small problem:** DNS didn't answer at first. Port 3000 was open, but ports 53 and 80 refused connections. A refusal meant the container was reachable and nothing was listening yet. The setup wizard simply hadn't been finished, and completing it fixed the problem.

## Testing before switching

I tested AdGuard directly before relying on it, because a broken DNS server makes it look as if the whole internet is down.

| Test | Result |
|---|---|
| 6 normal websites | All resolved |
| `doubleclick.net` | `0.0.0.0` (blocked) |
| `googleadservices.com` | `0.0.0.0` (blocked) |
| 20 repeated lookups | 20 answered |

## Switching the PC

In PowerShell as administrator:

```powershell
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ServerAddresses 192.168.0.131
ipconfig /flushdns
nslookup doubleclick.net
```

To undo it:

```powershell
Set-DnsClientServerAddress -InterfaceAlias "Ethernet" -ResetServerAddresses
```

I tried it on one PC first instead of changing the router, so a mistake couldn't affect every device at home.

## Limits

- **It's a single point of failure.** If the server is off, the PC can't look up websites until DNS is switched back. I didn't add a public DNS server as a backup, because Windows could then use it and skip the filter.
- **It can't block ads served from the same domain as the content,** such as YouTube ads.
- **Apps and browsers can bypass it** by using their own encrypted DNS.
- **The query log is sensitive.** It shows which sites each device looks up, so the dashboard needs a strong password.

Official project: [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome)
