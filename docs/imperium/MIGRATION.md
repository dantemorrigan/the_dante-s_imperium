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
