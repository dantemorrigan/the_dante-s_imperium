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


def qa_options(args):
    opts = []
    requests = getattr(args, "qa_spawn", None) or []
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
    options = qa_options(args)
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
    cmd = [str(engine)]
    if args.mode == "replay":
        cmd += ["-headless", "-replay", str(args.replay.resolve())]
    else:
        cmd += ["-win", "-quickstart", "-noshellmap", *options]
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
            p.add_argument("--qa-spawn", action="append", nargs=2, metavar=("TEMPLATE", "COUNT"),
                           help="offline QA build only: spawn this template per occupied slot")
            p.add_argument("--qa-speed", type=int, choices=range(1, 5),
                           help="offline QA build only: speed multiplier at skirmish start")
            p.add_argument("--qa-at", type=int, metavar="SECONDS",
                           help="offline QA build only: delay all spawns by 0 to 1800 simulated seconds")
    p = sub.add_parser("compare", help="compare two completed headless replay logs")
    p.add_argument("left", type=Path)
    p.add_argument("right", type=Path)
    args = parser.parse_args()
    try:
        if args.mode == "compare":
            result = comparison(read_result(args.left), read_result(args.right))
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
