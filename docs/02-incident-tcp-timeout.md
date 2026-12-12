# Incident: ping works, but every TCP connection times out

[Back to overview](../README.md)

| | |
|---|---|
| **Date** | 12 December 2026 |
| **Affected** | Access from my PC to the new Proxmox server |
| **Symptom** | `https://192.168.0.19:8006` timed out, but ping worked |
| **Cause** | The home router was altering IPv4 traffic between devices on the local network |
| **Fix** | Power-cycled the router |
| **Changes to the server** | None |

## Summary

The web page of my new Proxmox server wouldn't load, although the server answered ping. That looked like a firewall or service problem on the server. Packet captures at both ends showed that connection requests left my PC correctly but reached the server with changed hardware (MAC) addresses. The server treated them as meant for another device and ignored them.

## Network

| Device | Address | Connection |
|---|---|---|
| Router | `192.168.0.1` | |
| Main PC | `192.168.0.151` | Ethernet to the router |
| Proxmox server | `192.168.0.19` | Ethernet to the router |

Traffic between the PC and the server passes through the router's built-in switch.

## Investigation

### 1. What works and what doesn't

| Test from the PC | Result |
|---|---|
| Ping the server | Works |
| IPv4 TCP to seven ports, including 22 and 8006 | All time out |
| The same test over Wi-Fi instead of cable | Same failure |
| IPv6 TCP to ports 22 and 8006 | Connects, then stalls |
| IPv4 TCP to the router and to an internet server | Works |

What this showed:

- The services were running, because they accepted connections over IPv6.
- A closed port normally refuses a connection straight away. Here even closed ports timed out, so the packets were being lost.
- It wasn't the PC's cable or network card, because Wi-Fi failed the same way.

### 2. Checking the server

I couldn't copy text off the server, so it sent its diagnostics to my PC over the network.

- The service list showed Proxmox running.
- The firewall tables were empty and set to accept everything.
- The network card reported no damaged packets.
- The address and network bridge were set up correctly.

### 3. A wrong conclusion

At this point the evidence seemed to point to the server: the PC could reach everything else, and the server received traffic but didn't answer. The router was ruled out too early, because it answered its own connections normally.

That test only proved that the router could handle traffic *to itself*. It said nothing about traffic it passed *between* two devices.

There was another clue. Small UDP messages from the server never arrived at the PC, but large ones split into fragments did. So the problem affected both directions, and depended on the type of packet.

### 4. Capturing both ends

The next step was to record the same connection attempts on both machines. On the server:

```bash
tcpdump -nevi any tcp
```

| | Leaving the PC | Arriving at the server |
|---|---|---|
| Source MAC | The PC's | A different one, almost the same as the router's |
| Addressed to the server | Yes | No: marked `P`, meaning "for another host" |
| IP addresses and checksum | Correct | Correct |

All 52 IPv4 TCP packets in the capture had this problem. A simplified example, with the address removed:

```text
nic0  P  <router-like MAC>  IPv4  192.168.0.151.23215 > 192.168.0.19.8006: Flags [S]
```

The server's network card belongs to a bridge, so it receives packets meant for others and `tcpdump` could show them. Linux still drops them before any firewall rule or service sees them. That explains the silent timeouts.

## Cause

Something between the two machines changed the hardware addresses on IPv4 TCP and small UDP packets, while leaving ping and fragmented packets alone. The router was the only device between them.

My best explanation is the router's traffic acceleration feature using wrong or outdated address entries. I couldn't look inside the router, so **that part is a theory**. The altered packets themselves were measured.

## Fix and checks

I unplugged the router, waited 30 seconds and plugged it back in. About two and a half minutes after it went down, Proxmox was reachable.

| Check afterwards | Result |
|---|---|
| Ports 22 and 8006 | Connect |
| Closed port 9999 | Refused immediately, as it should be |
| Proxmox web page | Loaded 5 out of 5 times |

## Lessons

1. **Ping only proves that ping works.** TCP, UDP and ICMP can be handled differently along the way.
2. **A timeout and a refusal mean different things.** A refusal means the packet arrived. Silence means it was lost or dropped.
3. **Capture at both ends.** One capture shows what was sent. Only two can show what changed on the way.
4. **Check what a test really proves** before ruling something out.
5. **Don't change settings to see what happens.** The server was healthy, so changes there would only have added new problems.

## If it happens again

1. Power-cycle the router first.
2. Capture at both ends and compare the MAC addresses again.
3. Check for address spoofing. Unexpected MAC addresses can also be a sign of someone intercepting traffic. Compare the ARP table (`arp -a` on Windows, `ip neigh` on Linux) with the real addresses of the devices.
4. If it keeps coming back, connect the PC and the server through a small separate network switch, so their traffic no longer passes through the router.
