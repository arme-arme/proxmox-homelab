# Server setup

[Back to overview](../README.md)

## Hardware

| Part | Value |
|---|---|
| Laptop | HP EliteBook 2560p |
| CPU | Intel Core i5-2410M |
| Memory | 8 GB |
| Network | Built-in Ethernet, wired to the home router |

## Network settings

| Setting | Value |
|---|---|
| Hostname | `pve.home.arpa` |
| Address | `192.168.0.19/24` (static) |
| Gateway and DNS | `192.168.0.1` (the router) |
| Web interface | `https://192.168.0.19:8006` |

`home.arpa` is the domain name reserved for home networks, so it can't clash with a real website.

The browser shows a certificate warning because Proxmox creates its own certificate during installation.

The server sets its own static address, but the router doesn't know that and could give the same address to another device. A reservation in the router, which ties the address to the server's MAC address, prevents that. I checked that the reservations still work after a router restart.

## Package sources

A new Proxmox install uses the `enterprise` sources, which need a paid subscription. Under **pve → Updates → Repositories** I:

1. disabled the two `enterprise` sources
2. kept the two Debian sources, which provide normal and security updates
3. added the **No-Subscription** source

Then I checked for updates and found 44 waiting:

```bash
apt update
apt full-upgrade
```

Proxmox needs `full-upgrade`. Plain `apt upgrade` can hold back packages it depends on.

## Running with the lid closed

By default a laptop goes to sleep when the lid closes. I told the login service to ignore the lid and turned off sleep completely:

```bash
mkdir -p /etc/systemd/logind.conf.d
printf '[Login]\nHandleLidSwitch=ignore\nHandleLidSwitchExternalPower=ignore\nHandleLidSwitchDocked=ignore\nIdleAction=ignore\n' > /etc/systemd/logind.conf.d/lid.conf
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
systemctl restart systemd-logind
```

To check the setting, which should answer `s "ignore"`:

```bash
busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager HandleLidSwitch
```

To undo it:

```bash
rm /etc/systemd/logind.conf.d/lid.conf
systemctl unmask sleep.target suspend.target hibernate.target hybrid-sleep.target
systemctl restart systemd-logind
```

## Temperature check

A closed laptop can run warmer, so I checked the sensors:

```bash
cat /sys/class/thermal/thermal_zone*/temp
```

The values are in thousandths of a degree. Mine were 31, 39, 31, 25 and 40 °C. Two other sensors read 0 and are probably unused. A later check with AdGuard and Tailscale running peaked at 43 °C. I haven't measured it under heavy load yet.

The server now also [warns my phone](05-temperature-alerts.md) if it gets too hot.
