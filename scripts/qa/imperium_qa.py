#!/usr/bin/env python3
"""Local QA runner for the native macOS GeneralsX Zero Hour bundle."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import shlex
import signal
import subprocess
import tempfile
import time

CHECKPOINT = re.compile(r"REPLAY_CRC_CHECKPOINT\s+frame=(\d+)\s+inGame=(0x[0-9a-f]+)\s+replay=(0x[0-9a-f]+)", re.I)
GAME_TIME = re.compile(r"Game Time:\s*(\d+:\d+)/(\d+:\d+)")
STOCK_BASE = "Audio AudioEnglish English INI Maps Music Shaders Speech SpeechEnglish Terrain Textures W3D Window".split()
STOCK_ZH = "AudioZH AudioEnglishZH EnglishZH INIZH MapsZH MusicZH PatchZH ShadersZH SpeechZH SpeechEnglishZH TerrainZH TexturesZH W3DZH W3DEnglishZH WindowZH".split()


# Scenario inputs are bounded and apply only to a newly started local skirmish.
SCENARIOS = {
    "minimum": (("ChinaTankBattleMaster", 1),),
    "armored-mix": (("ChinaTankBattleMaster", 32), ("ChinaTankOverlord", 16),
                    ("GLATankScorpion", 24), ("ChinaInfantryRedguard", 24)),
    "airfield-load": (("ChinaPowerPlant", 4), ("ChinaAirfield", 4),
                      ("ChinaJetMIG", 12), ("AmericaJetRaptor", 12)),
    "dense-bases": (("ChinaPowerPlant", 16), ("ChinaAirfield", 12),
                    ("ChinaWarFactory", 20), ("ChinaTankBattleMaster", 48)),
    "nuke-setup": (("ChinaPowerPlant", 3), ("ChinaNuclearMissileLauncher", 1),
                   ("ChinaAirfield", 1), ("ChinaJetMIG", 4)),
    "limit-128": (("ChinaTankBattleMaster", 96), ("ChinaInfantryRedguard", 32)),
}
SPAWN_TICK = re.compile(r"\[ImperiumQA\] Applying spawn fixture on simulation tick (\d+)\.")
SPAWN_ROW = re.compile(r"\[ImperiumQA\] ([A-Za-z0-9_]+) player (\d+): spawned (\d+)/(\d+)\.")
SPEED_ROW = re.compile(r"\[ImperiumQA\] Offline skirmish speed requested: (\d+)x\.")
SPAWN_ERROR = re.compile(r"\[ImperiumQA\] (?:Ignored invalid|Unknown or unsupported)")
RUNTIME_ERROR = re.compile(r"fatal error|segmentation fault|sigsegv|exception type: exc_", re.I)


def scenario_requests(args):
    chosen = getattr(args, "qa_scenario", None)
    manual = getattr(args, "qa_spawn", None) or []
    if chosen and manual:
        raise ValueError("--qa-scenario and --qa-spawn cannot be combined")
    if chosen:
        return [[name, str(n)] for name, n in SCENARIOS[chosen]]
    return manual


def inspect_stress(log, scenario, slots, at, speed):
    expected = dict(SCENARIOS[scenario])
    seen, ticks, speeds, errors = {}, [], [], []
    with log.open(errors="replace") as stream:
        for line in stream:
            if event := SPAWN_TICK.search(line):
                ticks.append(int(event[1]))
            if event := SPEED_ROW.search(line):
                speeds.append(int(event[1]))
            if event := SPAWN_ROW.search(line):
                name, slot, actual, requested = event.groups()
                key = (name, int(slot))
                if key in seen:
                    errors.append("duplicate spawn report: " + name + " slot " + slot)
                seen[key] = (int(actual), int(requested))
            if SPAWN_ERROR.search(line) or RUNTIME_ERROR.search(line):
                errors.append(line.strip()[:250])
    summary = {}
    for name, requested in expected.items():
        by_slot = {slot: row for (item, slot), row in seen.items() if item == name}
        summary[name] = {"slots": len(by_slot), "expected_slots": slots,
                         "actual": sum(row[0] for row in by_slot.values()),
                         "expected": slots * requested, "reported_slots": sorted(by_slot)}
        if len(by_slot) != slots or any(row != (requested, requested) for row in by_slot.values()):
            errors.append("missing or incomplete placement: " + name)
    slot_sets = {tuple(row["reported_slots"]) for row in summary.values()}
    if len(slot_sets) > 1:
        errors.append("template reports cover different slots")
    allowed_ticks = {0, 1} if at == 0 else {at * 30}
    if len(ticks) != 1 or ticks[0] not in allowed_ticks:
        errors.append("fixture did not fire exactly once at the expected 30 Hz tick")
    if speed is not None and speeds != [speed]:
        errors.append("requested speed not reported exactly once")
    close = read_result(log)["logged_exit_code"]
    if close != 0:
        errors.append("clean shutdown not confirmed")
    return {"pass": not errors, "scenario": scenario, "checks": "spawn_and_shutdown_only",
            "ticks": ticks, "reported_speed": speeds, "placements": summary,
            "logged_exit_code": close, "errors": errors}


def read_result(log):
    frames, mismatch, conflicting, game_time = {}, None, False, None
    explicit_error = False
    engine_exit = None
    menu_ready = False
    with log.open(errors="replace") as stream:
        for line in stream:
            menu_ready |= "Shell::update() - Push completed" in line
            explicit_error |= any(tag in line for tag in
                                  ("REPLAY_CRC_MISMATCH", "REPLAY_CRC_NOT_VERIFIED"))
            found_exit = re.search(r"(?:GameMain\(\) returned with code|Exiting with code)\s+(-?\d+)", line)
            if found_exit:
                engine_exit = int(found_exit[1])
            found = CHECKPOINT.search(line)
            if found:
                frame, actual, expected = (int(found[1]), int(found[2], 16), int(found[3], 16))
                conflicting |= frame in frames and frames[frame] != actual
                frames[frame] = actual
                if actual != expected and (mismatch is None or frame < mismatch):
                    mismatch = frame
            found_time = GAME_TIME.search(line)
            if found_time:
                game_time = [found_time[1], found_time[2]]
    return {"checkpoints": frames, "first_mismatch": mismatch,
            "crc_error": explicit_error or mismatch is not None or conflicting,
            "menu_ready": menu_ready, "game_time": game_time, "logged_exit_code": engine_exit}


def comparison(left, right):
    different_frames = sorted(n for n in left["checkpoints"].keys() | right["checkpoints"].keys()
                              if left["checkpoints"].get(n) != right["checkpoints"].get(n))
    clean = all(result["checkpoints"] and not result["crc_error"] and result["logged_exit_code"] == 0 and result["game_time"]
                and result["game_time"][0] == result["game_time"][1] for result in (left, right))
    return {"pass": clean and not different_frames,
            "first_different_or_missing_frame": different_frames[0] if different_frames else None,
            "left_checkpoints": len(left["checkpoints"]), "right_checkpoints": len(right["checkpoints"]),
            "left_crc_error": left["crc_error"], "right_crc_error": right["crc_error"]}


NETWORK_CRC = re.compile(r"\[ImperiumNetworkCRC\] frame=(\d+) checksum=([0-9a-f]{8})", re.I)


def read_live_checkpoints(log):
    checkpoints, conflicts = {}, set()
    with log.open(errors="replace") as stream:
        for line in stream:
            if match := NETWORK_CRC.search(line):
                frame, checksum = int(match[1]), int(match[2], 16)
                if frame in checkpoints and checkpoints[frame] != checksum:
                    conflicts.add(frame)
                checkpoints[frame] = checksum
    return checkpoints, conflicts


def compare_live_checkpoints(left, right, min_minutes=0, tick_rate=30, interval=None):
    before, before_conflicts = left
    after, after_conflicts = right
    if not before or not after:
        return {"pass": False, "error": "both logs must contain live lockstep checkpoints"}
    lower, upper = max(min(before), min(after)), min(max(before), max(after))
    frames = sorted(frame for frame in before.keys() | after.keys() if lower <= frame <= upper)
    errors = [frame for frame in frames if before.get(frame) != after.get(frame)
              or frame in before_conflicts or frame in after_conflicts]
    # Default CRC cadence is 100 base frames. A gap common to both logs
    # must not count as evidence of continuous lockstep.
    interval = tick_rate * 100 // 30 if interval is None else interval
    if tick_rate not in (30, 60) or not 1 <= interval <= tick_rate * 100 // 30:
        raise ValueError("invalid simulation rate or CRC interval")
    for previous, current in zip(frames, frames[1:]):
        if current - previous != interval:
            errors.append(min(current, previous + interval))
            break
    seconds = (frames[-1] - frames[0]) / tick_rate if frames else 0
    return {"pass": len(frames) >= 2 and not errors and seconds >= 60 * min_minutes,
            "first_different_or_missing_frame": min(errors) if errors else None,
            "first_frame": frames[0] if frames else None, "last_frame": frames[-1] if frames else None,
            "checkpoints_in_scope": len(frames), "simulation_seconds_covered": seconds,
            "required_minutes": min_minutes}


def stock_assets(source, dest, names, required):
    present = {p.name.casefold(): p for p in source.iterdir() if p.is_file()}
    for name in required:
        if name.casefold() not in present:
            raise ValueError(f"{source}: missing {name}")
    dest.mkdir()
    for name in names:
        local = present.get(f"{name.casefold()}.big")
        if local:
            (dest / local.name).symlink_to(local.resolve())


def stage_movies(source, dest):
    for data in source.iterdir():
        if not data.is_dir() or data.name.casefold() != "data":
            continue
        directories = [data] + [path for path in data.iterdir() if path.is_dir()
                                and path.name.casefold() != "movies"]
        for directory in directories:
            for movies in directory.iterdir():
                if not movies.is_dir() or movies.name.casefold() != "movies":
                    continue
                target = dest / movies.relative_to(source)
                for movie in movies.iterdir():
                    if movie.is_file() and movie.name.casefold().endswith((".bik", ".bik.bak")):
                        target.mkdir(exist_ok=True, parents=True)
                        (target / movie.name).symlink_to(movie.resolve())


def qa_options(args):
    opts = []
    requests = scenario_requests(args)
    if len(requests) > 4:
        raise ValueError("use at most four --qa-spawn settings")
    total = 0
    for template, raw in requests:
        if not re.fullmatch(r"[A-Za-z0-9_]{1,127}", template):
            raise ValueError(f"invalid unit or building template: {template}")
        if not re.fullmatch(r"[0-9]{1,3}", raw) or not 1 <= int(raw) <= 128:
            raise ValueError("each --qa-spawn count must be between 1 and 128")
        total += int(raw)
        opts += ["-imperiumQaSpawn", template, raw]
    if total > 128:
        raise ValueError("total --qa-spawn objects must not exceed 128 per player")
    speed = getattr(args, "qa_speed", None)
    if speed is not None:
        opts += ["-imperiumQaSpeed", str(speed)]
    at = getattr(args, "qa_at", None)
    if at is not None:
        if not requests or not 0 <= at <= 1800:
            raise ValueError("--qa-at needs --qa-spawn and accepts 0 to 1800 simulated seconds")
        opts += ["-imperiumQaAt", str(at)]
    return opts


def run_game(args):
    late_game = getattr(args, "qa_late_game", False)
    qa_fullscreen = getattr(args, "qa_fullscreen", None)
    network_trace = getattr(args, "qa_network_trace", False)
    frontend = getattr(args, "qa_frontend", False)
    if frontend and late_game:
        raise ValueError("--qa-frontend cannot be combined with --qa-late-game")
    if network_trace and (late_game or scenario_requests(args) or args.qa_at is not None or args.qa_speed is not None):
        raise ValueError("--qa-network-trace uses the normal online, LAN or Direct IP menus")
    soak_minutes = getattr(args, "qa_soak_minutes", None)
    aging_rate = getattr(args, "qa_aging_rate", 1)
    if (soak_minutes is not None and (not late_game or not 2 <= soak_minutes <= 120)) or (aging_rate != 1 and not soak_minutes):
        raise ValueError("soak QA needs --qa-late-game and 2 to 120 simulated minutes")
    if qa_fullscreen and (not (late_game or network_trace or frontend) or min(qa_fullscreen) <= 0):
        raise ValueError("--qa-fullscreen requires a QA mode and positive dimensions")
    width, height = qa_fullscreen or (800, 600)
    if late_game and (scenario_requests(args) or args.qa_at is not None or args.qa_speed not in (None, 1)):
        raise ValueError("--qa-late-game uses its own immediate 1x fixture")
    options = ["-imperiumQaSpeed", "1"] if late_game else qa_options(args)
    resource = args.app.resolve() / "Contents" / "Resources"
    engine = resource / "bin" / "GeneralsXZH"
    for path in (engine, resource / "generalsx.big"):
        if not path.is_file():
            raise ValueError(f"Missing native Zero Hour bundle component: {path}")
    if args.mode == "replay" and not args.replay.is_file():
        raise ValueError(f"Replay not found: {args.replay}")
    args.out.mkdir(exist_ok=True, parents=True)
    job = Path(tempfile.mkdtemp(prefix=f"{args.mode}-", dir=args.out.resolve()))
    home, base, zh = job / "home", job / "Generals", job / "GeneralsZH"
    home.mkdir()
    stock_assets(args.base, base, STOCK_BASE, ["INI.big"])
    stock_assets(args.zh, zh, STOCK_ZH, ["INIZH.big", "MapsZH.big", "PatchZH.big"])
    if frontend:
        stage_movies(args.zh, zh)
    shutil.copyfile(resource / "generalsx.big", zh / "generalsx.big")
    if args.maps:
        dest = home / "Library/Application Support/GeneralsX/GeneralsZH/Maps"
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(args.maps, dest)

    stripped = ("DYLD_INSERT_LIBRARIES", "DYLD_FALLBACK_LIBRARY_PATH", "SDL_VIDEODRIVER",
                "SDL_AUDIO_DRIVER", "SDL_AUDIODRIVER", "SAGE_PATCH_CONFIG")
    settings = dict(HOME=str(home), CNC_GENERALS_PATH=str(base), CNC_GENERALS_INSTALLPATH=str(base),
               CNC_GENERALS_ZH_PATH=str(zh), CNC_ZH_LANGUAGE="english", SAGE_PATCH_DISABLED="1",
               DYLD_LIBRARY_PATH=os.pathsep.join(str(resource / n) for n in ("lib", "bin")),
               DXVK_WSI_DRIVER="SDL3", DXVK_HUD="0", DXVK_CONFIG_FILE=str(resource / "dxvk.conf"),
               FONTCONFIG_FILE=str(resource / "fontconfig/fonts.conf"), GX_BUNDLE_FONTS=str(resource / "fonts"),
               VK_DRIVER_FILES=str(resource / "MoltenVK_icd.json"),
               VK_ICD_FILENAMES=str(resource / "MoltenVK_icd.json"))
    if late_game:
        settings.update(IMPERIUM_QA_MASS_FIGHT="1", IMPERIUM_QA_LATE_GAME="1",
                        IMPERIUM_FRAME_TRACE="1", IMPERIUM_FRAME_TRACE_SAMPLES="1")
        if soak_minutes:
            settings.update(IMPERIUM_QA_SOAK_MINUTES=str(soak_minutes), IMPERIUM_QA_AGING_RATE=str(aging_rate))
        preferences = home / "Library/Application Support/GeneralsX/GeneralsZH"
        preferences.mkdir(parents=True, exist_ok=True)
        (preferences / "Options.ini").write_text(
            f"IdealStaticGameLOD = High\nStaticGameLOD = High\nResolution = {width} {height}\n",
            encoding="utf-8")
        (preferences / "Skirmish.ini").write_text(
            "Map = maps/twilight flame/twilight flame.map\n"
            "PlayerTemplate = 3\nStartingCash = 10000\n"
            "SuperweaponRestrict = No\nTickRate = 30\nUserName = Q_00A_00\n", encoding="utf-8")
    if network_trace:
        settings.update(IMPERIUM_NETWORK_CRC_TRACE="1", IMPERIUM_FRAME_TRACE="1", IMPERIUM_FRAME_TRACE_SAMPLES="1")
    cmd = [str(engine)]
    if args.mode == "replay":
        cmd += ["-headless", "-replay", str(args.replay.resolve())]
    else:
        display = ["-fullscreen", "-xres", str(width), "-yres", str(height)] if qa_fullscreen else ["-win"]
        startup = [] if frontend else ["-quickstart", "-noshellmap"]
        cmd += [*display, *startup, *options]
    logfile = job / "engine.log"
    if args.mode == "prepare-window":
        # Register a distinct LS application. exec keeps SDL in the registered PID;
        # direct spawning otherwise leaves some desktop tools unable to target it.
        app = job / "Imperium QA Play.app"
        macos = app / "Contents" / "MacOS"
        macos.mkdir(parents=True)
        bundle_id = "com.dantemorrigan.imperium.qa." + job.name.replace("_", "-")
        with (app / "Contents" / "Info.plist").open("wb") as stream:
            plistlib.dump({"CFBundleName": "Imperium QA Play", "CFBundlePackageType": "APPL",
                           "CFBundleExecutable": "play", "CFBundleVersion": "1",
                           "CFBundleIdentifier": bundle_id,
                           "NSHighResolutionCapable": True}, stream)
        q = shlex.quote
        launch = macos / "play"
        launch.write_text("#!/bin/sh\nset -e\n"
                          + "unset " + " ".join(stripped) + "\n"
                          + "".join(f"export {name}={q(value)}\n" for name, value in settings.items())
                          + f"cd {q(str(zh))}\n"
                          + "exec " + " ".join(q(arg) for arg in cmd)
                          + f" > {q(str(logfile))} 2>&1\n")
        launch.chmod(0o755)
        return {"pass": True, "mode": args.mode, "app": str(app),
                "profile": str(home), "log": str(logfile), "launched": False}

    env = {name: value for name, value in os.environ.items() if name not in stripped}
    env.update(settings)
    started = time.monotonic()
    timed_out = False
    with logfile.open("w") as stream:
        with subprocess.Popen(cmd, cwd=zh, env=env, stdin=subprocess.DEVNULL,
                              stdout=stream, stderr=subprocess.STDOUT, start_new_session=True) as proc:
            try:
                code = proc.wait(timeout=args.seconds)
            except (subprocess.TimeoutExpired, KeyboardInterrupt) as error:
                timed_out = True
                proc.send_signal(signal.SIGTERM)
                try:
                    code = proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    code = proc.wait()
                if isinstance(error, KeyboardInterrupt):
                    raise

    result = read_result(logfile)
    game_time = result["game_time"]
    if args.mode == "replay":
        passed = code == 0 and not timed_out and not result["crc_error"] and bool(result["checkpoints"])
        passed = passed and bool(game_time and game_time[0] == game_time[1])
    else:
        passed = code == 0 and result["menu_ready"]
    return dict(result, **{"pass": passed, "mode": args.mode, "exit_code": code,
                           "duration_seconds": round(time.monotonic() - started, 2),
                           "stopped_at_time_limit": timed_out, "log": str(logfile),
                           "profile": str(home)})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="mode", required=True)
    for name, help_text in (("smoke", "open the game briefly and verify menu init"),
                            ("window", "open a separate playable window with its own profile"),
                            ("prepare-window", "create a separate macOS app for visible testing"),
                            ("replay", "run an offline replay with strict CRC checks")):
        p = sub.add_parser(name, help=help_text)
        for option in ("app", "base", "zh", "out"):
            p.add_argument("--" + option, type=Path, required=True)
        p.add_argument("--maps", type=Path)
        if name == "replay":
            p.add_argument("--replay", type=Path, required=True)
        if name != "prepare-window":
            p.add_argument("--seconds", type=int, default={"smoke": 15, "window": 900, "replay": 180}[name])
        if name in ("window", "prepare-window"):
            p.add_argument("--qa-frontend", action="store_true",
                           help="stage original Bink movies and run the normal intro and live menu")
            p.add_argument("--qa-scenario", choices=SCENARIOS, help="named offline fixture")
            if name == "prepare-window":
                p.add_argument("--qa-late-game", action="store_true",
                               help="eight Brutal AI armies with complete bases and 128 troops each")
                p.add_argument("--qa-fullscreen", type=int, nargs=2, metavar=("WIDTH", "HEIGHT"),
                               help="run QA in native fullscreen at this render resolution")
                p.add_argument("--qa-network-trace", action="store_true",
                               help="log existing CRC and Present data for live network matches")
                p.add_argument("--qa-soak-minutes", type=int, metavar="MINUTES",
                               help="repeated combat waves in one offline match for this simulated age")
                p.add_argument("--qa-aging-rate", type=int, default=1, choices=range(1, 5),
                               help="speed between soak checkpoints, which are always measured at 1x")
            p.add_argument("--qa-spawn", action="append", nargs=2, metavar=("TEMPLATE", "COUNT"),
                           help="offline QA build only: spawn this template per occupied slot")
            p.add_argument("--qa-speed", type=int, choices=range(1, 5),
                           help="offline QA build only: speed multiplier at skirmish start")
            p.add_argument("--qa-at", type=int, metavar="SECONDS",
                           help="offline QA build only: delay all spawns by 0 to 1800 simulated seconds")
    p = sub.add_parser("compare", help="compare two completed headless replay logs")
    p.add_argument("left", type=Path)
    p.add_argument("right", type=Path)
    p = sub.add_parser("compare-network-crc", help="compare existing CRC checkpoints from two live clients")
    p.add_argument("left", type=Path)
    p.add_argument("right", type=Path)
    p.add_argument("--min-minutes", type=int, default=0)
    p.add_argument("--tick-rate", type=int, choices=(30, 60), default=30)
    p.add_argument("--crc-interval", type=int, help="custom match CRC interval in simulation frames")
    p = sub.add_parser("inspect-stress", help="verify actual fixture counts, timing and clean shutdown")
    p.add_argument("log", type=Path)
    p.add_argument("--scenario", required=True, choices=SCENARIOS)
    p.add_argument("--slots", required=True, type=int, choices=range(1, 9))
    p.add_argument("--at", type=int, default=0, metavar="SECONDS")
    p.add_argument("--speed", type=int, choices=range(1, 5))
    args = parser.parse_args()
    try:
        if args.mode == "compare":
            result = comparison(read_result(args.left), read_result(args.right))
        elif args.mode == "compare-network-crc":
            if args.min_minutes < 0:
                parser.error("--min-minutes cannot be negative")
            result = compare_live_checkpoints(read_live_checkpoints(args.left),
                                              read_live_checkpoints(args.right), args.min_minutes,
                                              args.tick_rate, args.crc_interval)
        elif args.mode == "inspect-stress":
            if not 0 <= args.at <= 1800:
                parser.error("--at must be between 0 and 1800")
            result = inspect_stress(args.log, args.scenario, args.slots, args.at, args.speed)
        else:
            if args.mode != "prepare-window" and not 1 <= args.seconds <= 7200:
                parser.error("--seconds must be between 1 and 7200")
            result = run_game(args)
    except (OSError, ValueError) as error:
        print(json.dumps({"pass": False, "error": str(error)}))
        return 2
    print(json.dumps(result, indent=2))
    return 0 if result["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
