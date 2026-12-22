# Service monitoring

[Back to overview](../README.md)

## Goal

I wanted to know when something in the home lab stops working, without having to look at the dashboard.

## How it works

A small Python service called [`homelab-watch`](../homepage/watch/homelab-watch) runs on the Proxmox host:

1. Every 30 seconds it checks each service.
2. After three failed checks in a row, about 90 seconds, it sends a notification through [ntfy](https://ntfy.sh).
3. After two good checks in a row, it sends "Back online" with how long the service was offline.
4. [Homepage](06-homepage-dashboard.md) reads some of its results for the status dots and the Internet card.

## What it checks

| Service | Counts as working when |
|---|---|
| Router | Its web page answers |
| Internet | A connection to 1.1.1.1 or 8.8.8.8 opens |
| Proxmox | Its web page answers |
| AdGuard Home | It answers a DNS question, which is the part my devices depend on |
| Homepage | Its health page answers |
| Docker containers | Every container is running and not unhealthy. Paused while [Homepage's login](06-homepage-dashboard.md#the-login) is on, because this check asks Homepage without a login |
| Tailscale | The server is connected to my private network |
| Main SSD, external SSD | Their [health check](11-disk-health.md) says they can be used |
| Temperature alerts | The [temperature check](05-temperature-alerts.md) ran in the last 4 minutes, and ntfy answers |

## Avoiding useless alerts

| Problem | What I did |
|---|---|
| A short hiccup | Three failures in a row are needed before an alert |
| The router fails, so everything behind it fails too | Only the cause is reported |
| The internet is down, so no message can be sent | Messages wait and are sent once it's back |
| AdGuard is down, so the server may not find ntfy's address | The address is looked up at 1.1.1.1 instead |

## The other new cards

| Card | Where the data comes from |
|---|---|
| Both SSDs | Their own [health check](11-disk-health.md) |
| Storage | Proxmox, through the read-only API key |
| VMs and LXCs | Proxmox, through the same key |
| Docker | Homepage's own Docker support |
| Internet and traffic | `homelab-watch` |

The traffic numbers are the server's own traffic, not the whole home network's.

## What went wrong: a false alarm

Right after installing it, I got "Offline: Temperature alerts" on my phone, although the temperature check was running normally.

- **Evidence:** the log showed the check running every minute. The same question, asked by a user without admin rights, failed with `Transport endpoint is not connected`.
- **Cause:** `homelab-watch` runs without admin rights, so it couldn't ask systemd whether the timer was on. It treated "I can't tell" as "offline".
- **Why the tests missed it:** they used a made-up answer for that question, so the missing rights never showed.
- **Fix:** the temperature check now [leaves a time stamp](../homepage/watch/temp-alert-heartbeat.conf) after every successful run, and the watcher looks at how old it is. This is also a better check, because it proves the script really ran and not only that it's switched on.

I kept the limited rights instead of giving the watcher admin access.

## Testing

**Before installing:** [17 automated tests](../homepage/tests/test_watch.py) cover the alert rules, every type of check and the web answers. Three of them use the real home network and only run when asked. The installer was also run against a fake Proxmox.

```bash
python3 homepage/tests/test_watch.py
```

**On the real server:**

| Check | Result |
|---|---|
| All ten service checks | Working |
| Disk, storage, internet, LXC and Docker cards | Live data |
| Test message | Arrived on my phone |
| Offline message | Arrived on my phone, through the false alarm above |
| Request from a device that isn't on the list | Refused |

I haven't switched off a real service to test it yet, so a real "Offline" followed by "Back online" is only covered by the automated tests.

## Security and limits

- **No admin rights.** systemd runs it as a temporary user with no special permissions.
- **Only the server and Homepage can read its results.** Other addresses get an error. The one exception is the empty [Minecraft terminal](08-minecraft-server.md) page, which holds no data and is open to the home network.
- **The ntfy topic works like a password,** so it stays on the server and isn't shown here.
- **It can't report its own server being off.** That needs a check from another device.
- **The main SSD is old.** It has logged errors it couldn't correct, so its [health card](11-disk-health.md) watches whether that number grows.

To turn the checks and notifications off:

```bash
bash setup.sh no-alerts
```
