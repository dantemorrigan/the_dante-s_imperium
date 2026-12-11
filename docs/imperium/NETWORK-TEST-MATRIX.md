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

Use the same build on every computer. The host listens for the lobby on UDP
8086 and the match on UDP 8088. Guests do not forward ports. In group matches,
the host confirms a separate UDP path for each guest and forwards traffic
between joined guests; this does not use a central server. The host must stay
connected. Two guests may share a public IPv4 with distinct UDP source ports and
different player names. Test both a shared NAT and independent routes.
Repeat readiness, slot changes and leave/rejoin with the first guest still
connected. Check that the host directs each start token to its own guest.

Group release gate: one host, two guests on separate routes, two-way orders
from all three players, matching live CRC, and at least one guest leaving
while the other continues. Also repeat a two-player Direct Connect and LAN
match. Do not count automated loopback transport coverage as a live match.

An internet match needs a reachable host endpoint; direct IP alone cannot
guarantee access behind CGNAT, restrictive firewalls, or a VPN kill switch.

## Required gate — Android over mobile data

- [x] Enabled UDP 8086 and 8088 forwarding to the Mac on the Huawei BE3 Pro.
- [x] On 2026-12-08, OnePlus 15R joined the Mac's public IPv4 over mobile data with Wi-Fi off. Both clients loaded Alpine Assault (2) and accepted construction dozer orders. The Mac confirmed the UDP 8088 match handshake and recorded lockstep checkpoints through frame 1900. Builds: macOS `46120df`, Android `f99c1fc`.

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

- [x] OnePlus 15R opened Direct Connect from the LAN lobby, showed and dismissed the keyboard in Remote IP, and reopened the panel three times in the same process. The Android DXVK patch serializes allocation imports with other operations on the shared allocation pool.
- [x] Verified a live Direct Connect join and short match in the mobile data check above.

### Long macOS / Windows lockstep check

Record one complete match per log with IMPERIUM_NETWORK_CRC_TRACE=1.
Use identical builds, data, mods and simulation rates. Swap hosts and repeat.
For each direction run:

```sh
python3 scripts/qa/imperium_qa.py compare-network-crc mac.log windows.log --min-minutes 60 --tick-rate 30
```

Use 60 for the experimental 60 Hz simulation and supply --crc-interval
when using a custom CRC cadence. Compare the first differing or missing
frame. A generated trace is only a comparator test, never a live match.
