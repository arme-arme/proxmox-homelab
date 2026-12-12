# Temperature alerts on my phone

[Back to overview](../README.md)

## Goal

The server is an old laptop running with its lid closed. I wanted a warning on my phone if it gets too hot, so I can decide whether to shut it down, even when I'm away from home.

## How it works

1. A systemd timer runs a small script every minute.
2. The script reads all the temperature sensors and takes the highest value.
3. At 80 °C or more, it sends a notification through [ntfy](https://ntfy.sh).
4. I connect with [Tailscale](03-tailscale.md), open Proxmox and shut the server down if needed.

| Situation | What happens |
|---|---|
| 80 °C or more | Urgent alert |
| Still hot | Reminder every 10 minutes, not every minute |
| Back to 70 °C or less | "Cooled down" message |

The gap between 80 and 70 °C stops it from sending message after message when the temperature hovers around the limit.

## The script

`/usr/local/bin/temp-alert`:

```bash
. /etc/temp-alert.conf
LIMIT=${1:-$LIMIT}
STATE=/run/temp-alert
MAX=$(cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | sort -n | tail -1)
C=$(( ${MAX:-0} / 1000 ))
NOW=$(date +%s)
LAST=$(cat $STATE 2>/dev/null || echo 0)
send() { curl -fsS -m 10 -o /dev/null -H "Title: $1" -H "Priority: $2" -d "$3" "https://ntfy.sh/$TOPIC"; }
if [ "$C" -ge "$LIMIT" ]; then
  if [ $((NOW - LAST)) -ge 600 ]; then
    send "Homelab is hot: $C C" urgent "Limit is $LIMIT C. Shut it down if it keeps rising." && echo "$NOW" > $STATE
  fi
elif [ "$LAST" -gt 0 ] && [ "$C" -le $((LIMIT - 10)) ]; then
  send "Homelab cooled down: $C C" default "Back to normal." && rm -f $STATE
fi
```

## Settings

The topic is the ntfy channel the messages go to. It gets a random name:

```bash
printf 'TOPIC=homelab-%s\nLIMIT=80\n' "$(openssl rand -hex 6)" > /etc/temp-alert.conf
```

## Running it every minute

`/etc/systemd/system/temp-alert.service`:

```ini
[Unit]
Description=Temperature alert
[Service]
Type=oneshot
ExecStart=/bin/bash /usr/local/bin/temp-alert
```

`/etc/systemd/system/temp-alert.timer`:

```ini
[Unit]
Description=Check temperature every minute
[Timer]
OnBootSec=1min
OnUnitActiveSec=1min
AccuracySec=5s
[Install]
WantedBy=timers.target
```

Turn it on:

```bash
systemctl daemon-reload
systemctl enable --now temp-alert.timer
```

## Testing

**With fake temperatures,** on a PC before installing it:

| Temperature | Expected | Result |
|---|---|---|
| 43 °C | Nothing | Passed |
| Just under 80 °C | Nothing | Passed |
| 80 °C | Alert | Passed |
| 88 °C, a minute later | No repeat | Passed |
| 88 °C, 10 minutes later | Reminder | Passed |
| 75 °C | Nothing yet | Passed |
| 65 °C | "Cooled down" | Passed |

**On the real server,** by pretending the limit is 20 °C:

```bash
bash /usr/local/bin/temp-alert 20
```

The notification arrived on my phone. The server hasn't actually reached 80 °C, so a real overheating alert hasn't happened yet.

## Security and limits

- **The topic name works like a password.** On the public ntfy server, anyone who knows it can read the alerts or send fake ones. That's why it's random and not shown here.
- **The messages contain only temperatures,** with no addresses or names, because they pass through someone else's server.
- **A crashed server can't send an alert.** Silence doesn't prove that everything is fine. Noticing that would need a check from another device.
- **Shutting down is manual.** Once it's off, someone has to press the power button, and devices using AdGuard can't look up websites until it's back.

A more private option for later is running my own ntfy server and reaching it over Tailscale.
