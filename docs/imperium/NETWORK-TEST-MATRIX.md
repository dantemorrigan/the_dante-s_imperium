# Imperium network smoke matrix

Use identical game data and compatible simulation profiles on both peers. A
visible room or a completed countdown is not a pass. Load a map, issue commands
from each peer, and confirm the same movement, production, and construction on
both screens. Record the platform and transport used for every scenario.

| Scenario | Host / guest | How to connect |
| --- | --- | --- |
| Physical LAN | Mac / Android on the same Wi-Fi | LAN discovery; no public IP or virtual adapter needed |
| Internet IPv4 | macOS host / Windows guest | Direct Connect to the Mac network's public IPv4 from a different Internet connection |
| Internet IPv4 (reverse) | Windows host / macOS guest | Direct Connect to the Windows network's public IPv4 from a different Internet connection |
| Radmin VPN | Windows / Windows | Join the same private Radmin network. Record normal LAN discovery separately; if unavailable, choose each device's virtual adapter address under Online IP, then use Direct Connect to the host's Radmin IP |
| Hamachi | Supported desktops in the same private mesh network | Same procedure using the Hamachi adapter and virtual IPv4 |

For the virtual networks, each peer's **Online IP** is its own adapter address;
the **remote IP** entered in Direct Connect is the host's address in the overlay.
Keep ordinary LAN on the existing **LAN IP** setting. Broadcast discovery and
joining by IP are distinct checks: some tunnels route unicast but don't forward
LAN broadcasts. Do not disable system firewall or VPN controls for the test.

The current Direct Connect match path accepts exactly one remote human.
Use the same build on both peers. The host listens for the lobby on UDP
8086 and the match on UDP 8088. The guest need not forward a port; the
match confirms its own UDP path rather than assuming it shares the lobby port.

An internet match needs a reachable host endpoint; direct IP alone cannot
guarantee access behind CGNAT, restrictive firewalls, or a VPN kill switch.

## Required pending gate — Android over mobile data

- [ ] At a maintenance window, add two UDP forwards on the Huawei BE3 Pro:
  8086 to the Mac's lobby socket and 8088 to its match socket. Keep the existing
  Wi-Fi and WAN settings. Defer router changes while someone relies on the link
  for work.
- [ ] With the Mac hosting on Wi-Fi and Android using mobile data with Wi-Fi off,
  join the router's public IPv4. Verify lobby entry, match start, and commands
  from both clients. Record the two revisions and the observed result.
- [ ] Keep this gate open until the match passes. The Wi-Fi Direct Connect test
  passed. The mobile attempt timed out at UDP 8086 and the Mac socket received
  no bytes during that attempt. The router's WAN IPv4 matched the external
  address and no forwarding rules were present at inspection.

## Verify both Internet directions

1. Run the same clean engine revision and use the same stock two-player map.
   Use different Internet connections and enter the host network's public
   IPv4 in **Direct Connect**.
2. For a host behind a home router, forward **UDP 8086 and 8088** to that
   computer's local IPv4 and allow inbound traffic for the game in the host
   firewall. The other player needs no forwarding as guest. The host's
   **Online IP** is the local adapter facing that router.
3. Create the Direct Connect room, join from the guest, and start the match.
   Both players should give orders and start construction. Verify that each
   action appears on both screens and let the game run several minutes.
4. Repeat with the roles reversed. Each player needs a reachable public
   endpoint when hosting. A host behind ISP CGNAT needs a public IPv4 or an
   alternative transport such as a private overlay or Generals Online.

Enable `IMPERIUM_NETWORK_CRC_TRACE=1` on both clients to record Direct Connect
stage markers and the existing live CRC. UDP 8086 is the lobby stage. If
that succeeds and the match handshake never finishes, check UDP 8088 and the
host firewall. Confirm matching CRC during the game as described in the
[playtest gates](../IMPERIUM-PLAYTEST-GATES.md).

### Android Direct Connect renderer follow-up

- [ ] Re-run Android LAN → Direct Connect on OnePlus 15R and verify the address field and live join after fixing the DXVK allocator crash. The frontend build completed a 2800×1272 → 1980×900 → 2800×1272 switch, then reproduced a native SIGSEGV in `DxvkMemoryAllocator::createAllocation` while drawing the Direct Connect screen. This crash occurs before an address is submitted.
