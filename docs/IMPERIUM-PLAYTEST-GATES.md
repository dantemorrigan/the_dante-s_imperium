# Imperium playtest gates

These checks distinguish a build that compiles from a build that is ready to play. GitHub smoke checks do not substitute for any of the hardware or multiplayer gates below.

## 1. Heavy battle: real presentation at 1×

Compare two engine builds on **the same machine**: the baseline without the collision change and a candidate with it. Both must have identical opt-in Present instrumentation, the same release-like build settings and the same game data. Do not compare exact 45/60 counts against legacy logs that only recorded intervals above 25 ms.

- Start a local skirmish on **Twilight Flame** with eight occupied slots; verify the **limit-128** fixture placed 96 BattleMasters and 32 Red Guards per slot (1,024 fixture units overall), using `--qa-scenario limit-128 --qa-speed 1` in the macOS QA runner. For a delayed spawn, also pass the same `--qa-at` value on both builds.
- Keep resolution, visual settings, camera position, teams, bots and initial commands identical. Use a fixed camera on active combat, not the menu or a view outside the battle. Keep a separate run for different camera or graphics settings. Use the preset fixture only offline.
- Use the same presentation mode and display refresh rate. Do not change the speed slider, skip rendering, or count simulation ticks as frames. Capture comparable 60-second combat segments after warm-up. Repeat three times per build, alternating baseline and candidate; keep all runs. Save the full log and the extracted contiguous whole 240-interval blocks from that phase. A block covering the load screen or the end of the battle is not part of the test.
- Run `python3 scripts/qa/imperium_qa.py inspect-stress FULL.log --scenario limit-128 --slots 8 --speed 1` to verify spawn and clean shutdown (pass `--at` if used), then `python3 scripts/qa/perf/present_budget.py COMBAT.log` on the selected blocks. Keep the logs rather than just the average FPS.
- Report real-time average Present cadence, worst-block p99, longest interval, counts above 16.67 ms and 22.22 ms, and Present failures for each run. API call duration is not GPU time. As a proposed 45-FPS acceptance gate, require at least 45 average FPS, at most 1% of sampled intervals above 22.22 ms, no interval of 100 ms or more, and no failed presents. Report 60-FPS results separately. This is a gate for the measured scene, not a guarantee on all maps or hardware.

### Late-game bases and simultaneous battles

Use the arm64 QA bundle and launch the app produced by
`imperium_qa.py prepare-window --app APP --base BASE --zh ZERO_HOUR --out LOGS --qa-late-game`.
The fixture uses Twilight Flame at 1× with eight Brutal AI armies, all
construction-menu building types for China, USA and GLA, and 128 combat
units per army. The observer visits three distinct paired fronts. Stock
game data stays on the local machine. For fullscreen on the 2560×1600 M1
display, add `--qa-fullscreen 2560 1600` and verify the in-game swapchain
buffer and FIFO present mode in the log.

Verify all eight `ImperiumLateArmy` rows and the per-slot building lists.
`ImperiumLateDestroyed` records buildings lost to enemy fire. Each
`ImperiumLateCombat` row gives hostile hits, hits near the base, surviving
fixture buildings, surviving fixture troops and confirmed hostile building
losses for each slot. Use complete Present blocks from second 8 through second 75.
Repeat this active window in each match. Record camera changes and keep them in the
combat timing. Keep the profiling run separate from scored runs.

### Long-session accumulation

Append `--qa-soak-minutes 60 --qa-aging-rate 4` for an accelerated offline
soak. The same process restores losses between clashes and keeps all eight
armies eligible for the next wave. The fixture suspends victory termination.
It leaves construction, damage, movement and collision behavior in use.
The aging rate is 1 by default for wall-clock accumulation.

Record simulated and wall ages, RSS by PID, building destruction, and the
log's CRC markers at the fresh, 15, 30, 45 and 60 simulated minute checkpoints.
Every scored window returns to 1×, warms up after resupply, and uses the
whole Present blocks inside its 67-second phase. Idle, fast-forward and
instrumented profile sections stay outside the FPS verdict. An offline
checkpoint is suitable for comparing simulations run with the same inputs.
The live cross-platform gate remains separate.

## 2. Simulation and sync

Run the same known retail replay on baseline and candidate with strict CRC verification, then use `python3 scripts/qa/imperium_qa.py compare BASELINE.log CANDIDATE.log`. A missing checkpoint or early exit is a failure, not a pass. Record both source SHAs. Repeat across the available native platforms before accepting simulation changes. This confirms replay determinism, not networking or GPU performance.

## 3. Live macOS ↔ Windows

Start from a matching pair of packages for a single revision. Both players should first use the same stock two-player map in **Multiplayer → Online → Custom Match**. On separate networks, verify lobby creation and join, countdown, correct spawn, orders and construction visible on both sides, and an end-of-match result on both clients. Then test the eight-slot case separately. For a failure, record the client platforms, source SHA, last successful stage, error text, and both logs/replays if available. A successful login, seeing the lobby, a loopback UDP test or a successful compiler run is not a live cross-play pass. Keep LAN, Direct IP and QuickMatch as separate checks.

For a timed network run, add `--qa-network-trace` when preparing the macOS
client. On Windows, from the matching QA package, use this PowerShell launch.

```powershell
$env:IMPERIUM_NETWORK_CRC_TRACE = '1'
$env:IMPERIUM_FRAME_TRACE = '1'
$env:IMPERIUM_FRAME_TRACE_SAMPLES = '1'
& '.\Play Imperium.exe' *> windows-network.log
```

This records the CRC already generated by the lockstep simulation and the
renderer’s Present cadence through the normal menu flow.
`imperium_qa.py compare-network-crc MAC.log WINDOWS.log --min-minutes 60`
requires an hour of overlapping matching checkpoints. Use the shared
frame-number range to extract aged combat Present blocks on each machine.

## 4. Direct IP over mobile data

The [Android over mobile data check](imperium/NETWORK-TEST-MATRIX.md#required-gate--android-over-mobile-data) passed on 2026-12-08 with macOS hosting. Keep the reverse hosting direction and extended cross-platform lockstep checks separate.
