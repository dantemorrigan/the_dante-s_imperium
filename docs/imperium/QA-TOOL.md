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
