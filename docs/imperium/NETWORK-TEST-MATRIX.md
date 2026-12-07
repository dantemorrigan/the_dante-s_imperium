# Imperium network smoke matrix

Use identical game data and compatible simulation profiles on both peers. A
visible room or a completed countdown is not a pass. Load a map, issue commands
from each peer, and confirm the same movement, production, and construction on
both screens. Record the platform and transport used for every scenario.

| Scenario | Host / guest | How to connect |
| --- | --- | --- |
| Physical LAN | Mac / Android on the same Wi-Fi | LAN discovery; no public IP or virtual adapter needed |
| Internet IPv4 | Mac on Wi-Fi / Android on mobile data | Direct Connect to a reachable public IPv4; run separately from LAN |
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
