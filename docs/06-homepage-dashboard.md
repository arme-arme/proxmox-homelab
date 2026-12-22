# Homepage dashboard

[Back to overview](../README.md)

## Goal

I had a separate address for every part of the home lab. I wanted one start page that links to everything and shows whether the server is healthy.

![The dashboard after the redesign: an evening lake, the title, three tabs and the main cards](images/homepage.jpg)

*The weather is hidden in this screenshot, and my city is left out of the published config.*

## Who did what

| Me | AI assistant (Claude Code) |
|---|---|
| Installed [Homepage](https://gethomepage.dev) in its own container on Proxmox, and decided what it should show | Made the theme, layout, widgets and links |
| Ran the setup script on the server and entered the logins | Wrote the setup script and tested it before I ran it |
| Checked that the finished page works | Checked the live data and wrote this page |

## What it shows

The page has three tabs, so the everyday things fit on one screen.

| Tab | Section | Contents |
|---|---|---|
| All | Top | Server CPU, memory, temperature and uptime, a logo, the title, web search, weather and clock |
| Home | Home Lab | Proxmox (containers, CPU, memory), AdGuard Home (queries, blocked requests), and the internet connection |
| Home | Quick Look | Minecraft, and the state of both SSDs |
| Home | Links | Six links I use every day |
| Health | Disks | The full [state of both SSDs](11-disk-health.md), with every error counter |
| Health | Storage and containers | How full the storage is, and the status, CPU and memory of each LXC and Docker container |
| Health | Network | Router, Tailscale and temperature alerts |
| Minecraft | Minecraft | Performance, players, mods, resource packs, address and a command terminal, described in [Minecraft server](08-minecraft-server.md) |

## The redesign

After a few days of use, the first version felt crowded: about 20 links, and every card on one long page. I wanted it to feel cozier, so I asked for choices for every part of the look and picked from them.

| Part | What I chose |
|---|---|
| Background | An evening lake with pink trees, drawn in code instead of using someone else's picture |
| Cards | Dark and slightly see-through, with rounded corners |
| Accent color | Rose |
| Top | A mountain logo and a handwritten "arme's home lab" title |
| Layout | Three tabs: Home, Health and Minecraft |
| Links | Cut from about 20 to the 6 I use |
| Extra | Fireflies that slowly glow over the lake |

| Me | AI assistant (Claude Code) |
|---|---|
| Showed example dashboards I liked, and asked for a logo and a title | Drew six backgrounds and five logos in code, and made a page to compare them |
| Chose every option above, and which links to keep | Wrote the theme, the fireflies and the new layout |
| Installed it on the server | Tested it on a copy of Homepage on my PC first, also at phone size |

**How it's made:** the background and the title are drawn as pictures by [`build.js`](../homepage/theme/build.js) and put straight into `custom.css`, so they need no separate picture files. The fireflies are a small script, [`custom.js`](../homepage/config/custom.js), that draws 24 dots about 30 times a second and stops while the tab is hidden.

**From outside my home,** the dashboard opens through [Tailscale](03-tailscale.md). The server passes on traffic to my whole home network, `192.0.2.0/24`, so my own devices on Tailscale can also reach the other pages at home, such as the router and AdGuard. An earlier version of this page said that only the dashboard's address was passed on, which was wrong.

This is convenient, but it also means that a stolen phone or a stolen Tailscale login reaches everything at home and not one page. [Tailscale's access rules](https://tailscale.com/docs/features/access-control) can narrow it later to certain devices, addresses and ports.
A green dot means the service answered, and a red one means it didn't. How the checks and phone notifications work is on its own page: [Service monitoring](07-service-monitoring.md).

## Files

| File | Purpose |
|---|---|
| [`settings.yaml`](../homepage/config/settings.yaml) | Theme and layout |
| [`widgets.yaml`](../homepage/config/widgets.yaml) | Top bar |
| [`services.yaml`](../homepage/config/services.yaml) | Home Lab, Health, Network and Minecraft cards |
| [`docker.yaml`](../homepage/config/docker.yaml), [`proxmox.yaml`](../homepage/config/proxmox.yaml) | Where Homepage finds Docker and Proxmox |
| [`bookmarks.yaml`](../homepage/config/bookmarks.yaml) | Links |
| [`custom.css`](../homepage/config/custom.css) | The look: background, cards, tabs and title, with the pictures built in |
| [`custom.js`](../homepage/config/custom.js) | The fireflies |
| [`theme/`](../homepage/theme/) | Where `custom.css` comes from: the drawings ([`scenes.js`](../homepage/theme/scenes.js)), the style and the build script |
| [`setup.sh`](../homepage/setup.sh) | Runs on the Proxmox host |
| [`homepage-password.sh`](../homepage/homepage-password.sh) | Switches [the login](#the-login) on and off |
| [`render.py`](../homepage/render.py) | Makes a card for each disk, VM, LXC and Docker container, and leaves out the Minecraft section when there is no such server |
| [`inside.sh`](../homepage/inside.sh) | Runs inside the Homepage container |

There are no real passwords in these files. Words like `@@PVE_SECRET@@` are placeholders that the script fills in on the server.

## Installing the customization

First [put in your own addresses](../README.md#addresses). Then copy the `homepage` folder from `ready` to the Proxmox host, and run:

```bash
bash setup.sh
```

The script:

1. Finds the Homepage container by its IP address.
2. Creates a read-only Proxmox account and API key.
3. Asks for the AdGuard login and checks that it works.
4. Looks up the disks, VMs, LXCs and Docker containers and makes their cards.
5. Installs the [service checks](07-service-monitoring.md).
6. Backs up the old settings and installs the new ones.
7. Checks that the page loads. If it doesn't, it puts the old settings back.

I run it again after adding a VM, LXC or Docker container, so it gets a card.

To undo the last change to the page:

```bash
bash setup.sh restore
```

The IP addresses in the script and config are examples, and `setup.sh` stops if it still finds them.

## The login

At first, everybody on my home network could open the page and see which services I run and how they are doing. Homepage has a password login of its own that is switched off by default, so I switched it on instead of adding another program.

Docker can't add a setting to a container that already exists. The script therefore makes a copy of the container with the same settings plus the login, compares the two, and only then replaces the old one. On the Proxmox host:

```bash
bash homepage-password.sh check
bash homepage-password.sh on
```

`check` changes nothing on the running page. `on` asks for a password of at least 12 characters, which stays invisible, and then tests the result. If the page still opens without a password, it goes back by itself. To undo it:

```bash
bash homepage-password.sh off
```

**What to know:**

- **Keep the stopped container `homepage-before-login`.** `off` needs it.
- **For a new password,** run `off`, then `on`.
- **Before `setup.sh`,** run `off`, and `on` again afterwards. `setup.sh` reads the page without a login, so it would take the login page for a broken one and put the old page back. It now stops first and says so.
- **An update of Homepage** replaces the container, and the login with it. I plan to run `off`, update, then `on`, but haven't tried that yet.
- **One service check is paused** while the login is on: the one for the [Docker containers](07-service-monitoring.md), because it asks Homepage without a login. The check that Homepage itself is up still works, because its health page stays open.
- **The script is made for my setup:** Homepage started with a single `docker run`, not with Docker Compose. It stops if it finds something else.

**What went wrong:** the first version expected Docker Compose, and the second was too strict and stopped at two harmless differences, such as the same folders listed in another order. Both stopped before changing anything, which is why the script compares first.

## Testing

**Before installing,** against a fake Proxmox on a PC:

| Test | Expected | Result |
|---|---|---|
| First install | New page installed | Passed |
| Wrong AdGuard password | Asks again | Passed |
| Password with special characters | Saved correctly | Passed |
| Second run | Uses the saved logins | Passed |
| Broken config | Old page comes back | Passed |
| No AdGuard login | Installs without the numbers | Passed |
| Manual restore | Old page comes back | Passed |

**On the real server,** after installing:

| Check | Result |
|---|---|
| Homepage's own config check | No errors |
| Proxmox card | Live data, 2 of 2 containers running |
| AdGuard card | Live data, 495 of 4,046 queries blocked (about 12%) |
| Proxmox, AdGuard and router status | All answered |
| Login | Without a saved login, the page, its data and its Docker information all lead to the login page |

The undo and the automatic rollback were only tested on the fake setup. The undo of the login was only tested on a copy.

**A mistake I fixed later:** the first version of the script tried to restart Homepage as a normal system service, but mine runs in Docker. The page still changed, because Homepage rereads its settings by itself. The script now checks for Docker first.

## Security and limits

- **The Proxmox account can only look.** It has the `PVEAuditor` role, no password, and an API key with its own separate permissions.
- **The AdGuard login is the full one.** The Homepage widget uses the same login as the AdGuard web page, so the saved password could change settings.
- **Logins are stored as plain text on the server.** The script limits those files to their owner, but anyone with root access can read them.
- **Logins don't show up in the page's service list.** I checked what Homepage sends to the browser there, and the usernames and passwords weren't in it.
- **The login has limits.** The page uses `http`, so the password crosses my home network unencrypted, and I use it nowhere else. It is also stored as plain text in the container's settings, where root can read it. From outside, only my own devices on Tailscale can reach the page. It isn't open to the internet.
- **Homepage can talk to Docker directly.** That's how it shows container status, but Docker access is powerful: someone who broke into Homepage could control the other containers on the same Docker. A read-only helper in between would be safer.
- **It runs on the server it watches.** If the server is off, the dashboard is off too.
