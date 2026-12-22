# Minecraft server

[Back to overview](../README.md)

## Goal

I wanted a modded Minecraft server that:

- I can start and shut down from the Proxmox page
- friends can join through a normal address
- shows its performance on my [dashboard](06-homepage-dashboard.md)
- doesn't put the rest of my home network at risk, although it can be reached from the internet

![The Minecraft section on the dashboard](images/minecraft.jpg)

*The friends' address and the player's name are hidden in this screenshot.*

## Who did what

| Me | AI assistant (Claude Code) |
|---|---|
| Decided what the server should do and which kind of mods it should have | Picked versions that work together and wrote the installer |
| Ran the installer, accepted the license and chose the passwords | Tested the server with all its mods on a PC first |
| Reserved the address in the router | Wrote the statistics tool, the web terminal and the firewall rules |
| Chose the mods, which ones win in a conflict, and later added Ore Harvester | Found matching versions, solved the conflicts and tested them together |
| Noticed that blocks wouldn't break, and that grass, ping and game speed were fine | Found the mod behind it and fixed it |
| Set up automatic backups and came up with the chat warnings | Wrote the [script for the warnings](12-backups.md) |
| Set up the playit.gg account, agent and tunnel | Found out why the first tunnel didn't work, and wrote this page |

## How it fits together

```mermaid
flowchart LR
    Friend[Friend] --> Playit[playit.gg]
    Playit --> Agent
    subgraph MC[Minecraft container]
      Agent[playit agent] --> Game[Minecraft]
      Stats[Statistics and terminal] --> Game
    end
    Agent -. opens the tunnel from inside .-> Playit
    Home[Player at home] --> Game
    Watch[Proxmox host] --> Stats
    Page[Dashboard] --> Watch
    MC -. blocked .-x LAN[Other home devices]
```

| Part | Choice | Why |
|---|---|---|
| Game version | 1.21.1 with NeoForge | The newest version that Mekanism, the main mod, supports |
| Container | Unprivileged LXC, 3 of 4 CPU threads, 4.5 GB memory, low CPU priority | AdGuard must keep answering while people play |
| Start | By hand in Proxmox | It only uses power and memory when somebody plays |
| Backups | The world is saved before every start, newest 5 kept. The whole server goes to [another disk](12-backups.md) every 3 hours | A broken world, mod or disk can be undone |

## Security

A game server for friends is the first thing in my home lab that strangers can reach, so I planned for it being attacked.

| Risk | What protects against it |
|---|---|
| Opening my router to the internet | No open ports. The playit.gg agent connects from the inside out |
| Strangers joining | Only real Minecraft accounts on an allow list can join |
| Somebody breaking in through a game or mod bug | The container's firewall blocks new connections to the home network. The game runs as a user without admin rights |
| The game's remote control port | Blocked from outside the container, with a random password |
| Tampered downloads | NeoForge, playit.gg and every mod are fixed versions, checked against a checksum |
| Guessing the web terminal's password | Five wrong tries block that device for five minutes. Only a scrypt hash is stored |
| A player sending HTML in the chat | The terminal shows the log as plain text, and its page only runs its own script |

The firewall rules are in [`nftables.conf`](../minecraft/server/nftables.conf).

## Installing it

First [put in your own addresses](../README.md#addresses). Then copy the `minecraft` folder from `ready` to the Proxmox host, and run:

```bash
bash setup.sh                  # make the container, or update it
bash setup.sh friends          # connect playit.gg
bash setup.sh address NAME     # show the friends' address on the dashboard
bash setup.sh add PLAYER       # let a player join
bash setup.sh new-world        # start a new survival world, the old one is kept
```

The IP addresses are from my network, so they need changing anywhere else.

**Players** need the same mods. They import [`homelab-curseforge.zip`](../minecraft/homelab-curseforge.zip) in the CurseForge app, which then downloads the mods itself. One mod isn't on CurseForge, so it's inside the file: [Better Mount HUD](https://modrinth.com/mod/better-mount-hud), licensed under GPL-3.0.

## Mods from two worlds

The server started with 18 mods. Later I wanted everything from two collections:

| Collection | Made for |
|---|---|
| My own choice of game mods, such as Applied Energistics 2 and Quark | NeoForge, Minecraft 1.21.1 |
| 48 files that make the game faster and nicer | **Fabric**, Minecraft **1.21.11** |

Fabric and NeoForge are two different systems for loading mods, and a mod for one normally doesn't run on the other. My rule was that the second collection wins if two mods don't fit together.

**How they were combined**

1. Every file was identified by its checksum, not by its name.
2. For each one, a version for NeoForge and Minecraft 1.21.1 was looked up.
3. 11 mods exist only for Fabric. They run through [Sinytra Connector](https://modrinth.com/mod/connector), only in the players' game and never on the server.
4. Exact versions and checksums were written to [`mods.lock.json`](../minecraft/mods.lock.json), so the server and all players get the same files.

**Result:** 37 mods on the server and 81 in the game. 41 of the 48 files made it in some version. Six others were helper files that nothing needed, and one didn't work.

**Problems the test start found**

| Problem | Cause | Solution |
|---|---|---|
| The game refuses to start | Continuity needs Connector, which was missing | Added Connector and its Fabric API |
| The server refuses to start | FastSuite needs Placebo. My list took FastSuite from another site and missed that | Added Placebo |
| Part of the loading crashes | Cape Provider looks for code that has that name only on Fabric | Left out |
| Over 600 error lines while loading | Controlify and RRLS both want to control the first loading screen | One setting, so RRLS leaves that screen alone |

None of these could be seen from the list of mods. Only starting the real server and a real game showed them.

**Since then:** Ore Harvester, which mines a whole ore vein at once, and the library it needs were added. That makes 39 mods on the server and 83 in the game. All other mods kept their exact versions.

## What went wrong: blocks that wouldn't break

After starting a new survival world, I couldn't break any blocks. Only grass worked. The server ran at full speed, and the connection was fine.

| Check | Result | What it told me |
|---|---|---|
| The newest mod, Ore Harvester | Its files and code were fine | The obvious suspect was innocent |
| Mining directly on a test server | Every block broke in the right time | The server was fine |
| A real game with the same mods | Mining began again 20 times a second, so no block was ever finished | The fault was in the players' game |

**Cause:** Debugify, a Fabric mod that repairs small game bugs. One of its fixes answers the question "is this still the same tool?". NeoForge asks the opposite at that place: "should mining start over?". Connector moved the fix across without turning the answer around, so "yes, same tool" became "yes, start over".

It had been there since the two collections were combined. Nobody noticed, because in creative mode blocks break at once, and so does grass in survival.

**Fix:** only that one repair is [switched off](../minecraft/pack/overrides/config/debugify.json). In the same test game, a block then broke after 18 ticks, just under a second, and a vein of five ores broke together.

**Lesson:** the first test with all mods only checked that the game started, joined and looked right. It should have included breaking a block in survival.

## What went wrong: the tunnel that led nowhere

playit.gg gave me an address, but nobody could have joined through it.

| Check | Result | What it told me |
|---|---|---|
| Look up the address | Found, with the right kind of record | The name was fine |
| Ask the server at home | Answered in 9 ms | The server was fine |
| Ask through playit.gg | Connected, but no answer | The break was between playit.gg and the container |
| Read the agent's log | Connected, with `tunnel_count=0` | The agent had no tunnel |

**Cause:** the tunnel belonged to an agent I had made on the website, and no program was running for it. The agent on my server was a different one and had no tunnel.

**Fix:** a new tunnel on the right agent. After that the server answered 3 out of 3 times through the internet.

The dashboard now tests the friends' address through the internet all the time, next to the direct test at home. If only one of them fails, I know which side to look at.

## Testing

**On a PC, before installing:**

| Test | Result |
|---|---|
| The real server with all 37 server mods | Started without errors |
| Making about 1,200 pieces of new land | Full speed, no errors |
| A real game with all 81 mods joining that server | Joined, menus and new blocks looked right |
| Stop | World saved, clean shutdown |
| Backup, then unpacking it | Identical to the world |
| [13 automated tests](../minecraft/tests/test_mc.py) for the statistics and the terminal | Passed |
| Installer against a fake Proxmox, including wrong input | Passed |
| The server with 39 mods, after adding Ore Harvester | Started without errors, full speed |
| Breaking blocks in a real survival game, after the fix | Works |

**On the real server:**

| Test | Result |
|---|---|
| Game speed with nobody playing | 20 ticks a second, which is full speed |
| Remote control and statistics ports, from my PC | Blocked |
| Terminal commands without logging in | Refused |
| Joining through playit.gg without a Minecraft account | The server demands a signed-in account |
| Starting a new world | Worked, and the old world was kept |
| Breaking blocks, after the fix | Works |
| One player with all the mods | Full speed, 8–11 ms per tick, where 50 is the limit |
| Laptop temperature | About 69 °C during the installation, 53–56 °C with one player |

**Not tested yet:** several people playing at once, a real player who isn't on the allow list, and the rule that stops the container from reaching my home network.

## Limits

- **The laptop is from 2011.** It runs the mods well with one player. How it copes with several players exploring at once is still open.
- **All mods have to be updated together.** A player with a different version of a game mod can't join.
- **The terminal password isn't encrypted on its way.** It only works inside my home network, and I use a separate password for it.
- **Friends depend on playit.gg.** If it's down, only players at home can join.
- **Backups are restored by hand.** I've done it once and it worked, as described in [Backups](12-backups.md).
