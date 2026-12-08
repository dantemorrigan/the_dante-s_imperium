# Imperium QA controller (macOS)

This local CLI runs only a supplied native GeneralsX Zero Hour app and reads
its output. It does not expose a server, install a background agent, inject
keyboard/mouse input, or control the desktop by itself. It is suitable for issuing QA
commands through an existing authorized terminal connection.

```bash
base="/path/to/installed/Generals"
zh="/path/to/installed/Generals Zero Hour"
app="/path/to/GeneralsXZH.app"
out="/path/to/local/qa-results"

python3 scripts/qa/imperium_qa.py smoke --app "$app" --base "$base" --zh "$zh" --out "$out"
python3 scripts/qa/imperium_qa.py window --app "$app" --base "$base" --zh "$zh" --out "$out"
python3 scripts/qa/imperium_qa.py prepare-window --app "$app" --base "$base" --zh "$zh" --out "$out"
python3 scripts/qa/imperium_qa.py replay --app "$app" --base "$base" --zh "$zh" --out "$out" --replay match.rep
python3 scripts/qa/imperium_qa.py compare mac-engine.log windows-engine.log
```

- **smoke** opens the menu briefly and stops only the process it started.
  **window** leaves a playable window open for manual input, with a 15-minute
  default limit. Use `--seconds` to change the limit. Neither mode certifies that a
  match was played. Saving a replay in that window stores it in the reported
  isolated profile under `Library/Application Support/GeneralsX/GeneralsZH/Replays`.
- **prepare-window** generates a separately registered macOS .app in the new
  run directory. Open the reported .app in Finder or select it directly in an
  existing authorized Computer Use session. Unlike an unregistered shell child,
  it can be targeted as an app. This command prepares but does not open the window.
- **replay** executes recorded match commands, with no GUI. For a custom map,
  pass `--maps /path/to/Maps`. Success requires exit zero, at least one CRC
  checkpoint, matching CRCs and completion. A single-player or replay pass
  does not verify a live LAN session.
- **compare** accepts two raw, completed engine logs for the exact same 30 Hz
  replay, same engine commit and retail data. Reports the first divergent or
  missing checkpoint. A mismatch within either individual log fails the
  comparison even when both platforms computed the same bad checksum.
- The output is JSON with status, elapsed wall time and log path. Every run
  has a new profile and an allowlisted staging view of the stock-named BIG
  files. Installation archives are referenced, not modified. Keep the
  per-run directory if you need the replay or diagnostic files.

Windows gameplay and actual two-host synchronization still require a Windows
run. The tool does not measure renderer frame times or simulate live gestures.

## Play the latest local macOS build in Finder

Update the Finder entry whenever a new packaged candidate is ready.

```bash
./scripts/build/release/install-macos-latest.sh "/path/to/Imperium Zero Hour.app"
```

Open **Imperium Zero Hour Latest.app** in your **Applications** folder.
The installer keeps the signed app by revision and updates the same Finder
entry. The normal launcher uses your existing game-data settings.

## Offline stress controls (development build only)

These flags require a native executable built from the Imperium source with
the stress fixture; the upstream 1.0.10 release does not provide them. Open
the generated window, choose an offline **Skirmish** map and set all slots.

```bash
python3 scripts/qa/imperium_qa.py prepare-window --app "$app" --base "$base" --zh "$zh" --out "$out" \
    --qa-spawn AmericaVehiclePaladin 80 --qa-spawn AmericaPowerPlant 12 --qa-speed 3 --qa-at 300
```

Counts are per occupied slot, capped at 128 total objects per slot and four
template requests. Placement uses existing terrain/overlap checks, so dense
terrain can reduce the actual count. The engine reports actual spawns.
The fixture is intended for a **new local skirmish**; it is not replayable and
does not alter LAN or internet matches. Use `--qa-at` to schedule one spawn at
0–1800 seconds of simulated game time, independently of the speed multiplier.
The example spawns at the five-minute game mark. This is not a seek/restore
feature, and it does not modify a match that was started without these flags.

## Crash-regression matrix

Use one `--qa-scenario` in place of manual `--qa-spawn` arguments:

| Preset | Fixture | Separate action check |
| --- | --- | --- |
| `minimum` | One tank per slot | Tick 0 and a nonzero tick, spawn and clean shutdown. |
| `armored-mix` | Light/heavy tanks and infantry | Opposing formations attack while the camera is on combat. Confirm casualties and projectile/impact FX. |
| `airfield-load` | Power, airfields, MiGs and Raptors | Select, move, attack, return and land. Verify actual orders and aircraft cycling. |
| `dense-bases` | Power plants, airfields, factories and tanks | Inspect placement, production, destruction and effects with the camera both on and away from combat. |
| `nuke-setup` | Power, silo, airfield and MiGs | Note active timer, fire once in a local match, watch the impact and continued play. A spawned silo alone does not count. |
| `limit-128` | 128 objects requested per slot | Compare actual placements to the cap, target 8 occupied slots on Twilight Flame; inspect performance after spawns settle. |

```bash
python3 scripts/qa/imperium_qa.py inspect-stress engine.log --scenario nuke-setup --slots 2 --at 0 --speed 4
python3 -B -m unittest discover -s scripts/qa -p 'test_imperium_qa.py'
```

The inspector requires the expected tick, actual placements per slot and clean
shutdown. It cannot certify simultaneous combat, damage, particles, frame time,
or network behavior. For those, inspect the rendered battle and measure frame
time before and during effects. Avoid reporting the one-time setup spike as
steady-state simulation, and record visible unit counts/casualties alongside
performance. Use a reproducible live scenario in addition to headless replays.

The QA fixtures do not overwrite normal replays. The stock Windows and Mac
playtest builds may predate later offline-only fixture corrections.

## Keep simulation and rendering separate

In native Zero Hour offline Skirmish, game speed controls simulation ticks,
not the graphics frame cap. The default 30 ticks/s is 1×. Use 1× and the same
resolution, render cap, camera path and effects settings for all performance
comparisons. Record real-time render frame duration independently from game
time. Accelerated runs are useful to reach a gameplay state and expose crashes,
but must not be used as the real-time performance baseline.

Native Mac spot check: the same 192-unit fixture (144 tanks, 48 infantry across
two slots) kept a 60 FPS cap at both 1× and 4×. The 4× game clock advanced about
31 seconds over roughly eight wall-clock seconds after loading. Both sessions
closed normally. This is a timing/spawn check; it is not evidence that a
sustained firefight holds 60 FPS. A separate local missile test confirmed the
cooldown, launch, rendered smoke/fire particles, destruction of a nearby
fixture structure and continued play; its 4× performance figures are invalid as
a benchmark. The regular eight-slot replay still passed after the timing change.
