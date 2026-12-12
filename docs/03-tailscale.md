# Remote access with Tailscale

[Back to overview](../README.md)

## Why not port forwarding

Forwarding port 8006 on the router would put the Proxmox login page on the public internet, where anyone can find it and try passwords.

Tailscale is a VPN built on WireGuard. Only devices signed in to my account can reach the server, and no router ports need to be opened.

## Setup

In the Proxmox shell:

```bash
apt update && apt install -y curl
curl -fsSL https://tailscale.com/install.sh | sh
tailscale up --accept-dns=false
```

The last command prints a link for signing the server in. `--accept-dns=false` stops Tailscale from changing the server's own DNS settings.

To see the server's Tailscale address:

```bash
tailscale ip -4
```

I then installed the Tailscale app on my phone and signed in with the same account.

## How to test it

Turn off Wi-Fi on the phone, so it uses mobile data, and open:

```text
https://<tailscale-address>:8006
```

Testing on home Wi-Fi proves less, because the phone is already on the same network as the server.

## Keeping it secure

- The Tailscale account now leads to the server, so it needs a strong password and two-factor login.
- Devices normally have to sign in again after a set time. For a server, that can be turned off with **Disable key expiry** in the Tailscale admin page. If the server is ever lost or sold, it must be removed there.
- A lost phone should be removed from the same page straight away.

Official guide: [Tailscale on a Proxmox host](https://tailscale.com/kb/1133/proxmox)
