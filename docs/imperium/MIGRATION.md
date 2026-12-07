# The Dante's Imperium: Zero Hour engine migration

The working tree replaces the previous Godot prototype with
GeneralsX at `b5e1117e473acf496d453f2ce285c12d1baa9a70` (1.0.10).
See [GeneralsX](https://github.com/fbraz3/GeneralsX) and [LICENSE.md](../../LICENSE.md).
The [Apple port](https://github.com/ammaarreshi/Generals-Mac-iOS-iPad) is an
input reference, not a second multiplayer stack. Retail game data and binaries
from game installations are never staged in this repository. Historical Godot
commits remain available through Git; this migration is not a history rewrite.

Upstream workflows are archived here pending review for this repository.
They can reference upstream secrets, branches or deployments; do not activate
them wholesale.

## Verification gates

1. Native macOS arm64 / Windows x64 builds from the same commit, both reading
   matching stock game data. Baseline 30 Hz; record map and INI fingerprints.
2. Same replay with simulation CRC checkpoints on both platforms.
3. Real Mac / Windows sessions via LAN discovery and by manual IP, with host
   roles swapped. For internet, test separate networks; a private NGMP lobby
   is a separate test, not proof of direct-IP support.
4. Dense eight-slot AI match, then eight-slot mixed human/AI match. Fix the
   seed, map, commands and asset fingerprints. Measure simulation ms per
   tick (p50/p95/p99), rendering frame times, memory growth, unit count and
   the first divergent CRC. Repeat a match to catch growth between games.
   Keep the deterministic simulation unchanged until a bottleneck is measured.
5. On a physical Mac trackpad, check two-finger scroll, secondary click,
   drag selection, camera and zoom, then retest a wheel mouse.

## Initial baseline: 2026-12-07

- Upstream GeneralsX 1.0.10 macOS arm64 release initialized Vulkan and the main
  menu with locally staged Zero Hour BIG archives. The bundled original Windows
  executable and Wineskin wrapper were not used. Windows was not run.
- Replay-suite revision `f729b95` (2026-11-28), native Mac release, with
  local archive set from a packaged 1.04-GT8.5 installation. All four strict
  tests reached frame 100 and reported a CRC mismatch: macOS and Linux
  two-player stock-map recordings, and macOS and Linux six-player custom-map
  recordings. This is a replay compatibility finding, not a live network
  desync. The fixture revision predates the engine merge and the installed
  archives are not a verified clean stock reference. Next, record and replay
  a fresh 30 Hz match with the exact same build and asset hashes.
- Multiplayer > LAN > Direct Connect already exists in this source for IPv4.
  Stock LAN discovery/join uses UDP 8086; its match transport uses UDP 8088.
  No WAN/NAT traversal is implied by that UI. NGMP is a separate online path.
- Stock Twilight Flame is an eight-slot test candidate. The upstream six-slot
  replay is not a substitute for an eight-player performance run.

## Fresh native Mac recordings

- GeneralsX 1.0.10, Alpine Assault: controlled one slot against one AI, issued
  production input, saved a 00:19 recording, then passed two independent strict
  replays with the same first checkpoint.
- Same engine and asset set, Twilight Flame: one controlled slot and seven
  hard AI slots, saved a 02:04 recording, then passed strict replay without a
  detected CRC mismatch. The live test was ended manually, not played to a win.
- During the first two minutes of Twilight Flame, 18 process samples over
  85 seconds showed approximately 454–535 MiB RSS, without growth over that
  sample window. This is a startup/early-match baseline, not a late-game,
  large-army, frame-time or leak benchmark. No live Windows result yet.
