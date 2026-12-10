#!/bin/bash
# Non-destructive QA against a compiled ImperiumLauncher.
set -euo pipefail
launcher="${1:?Usage: macos-launcher-game-files.sh /path/to/ImperiumLauncher}"
test -x "$launcher"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
# macOS temporary paths can begin with the /var symlink; supply canonical paths.
work="$(cd "$work" && pwd -P)"
python3 - "$launcher" "$work" <<'PY'
import json
import os
from pathlib import Path
import struct
import subprocess
import sys

launcher, temp = sys.argv[1:]
temp = Path(temp)
root = temp / "Game"
receipt = temp / "status.json"
base, zh = root / "Generals", root / "GeneralsZH"
outside = temp / "Game-manual"

def assets(path, names):
    path.mkdir(parents=True)
    for name in names:
        # Valid header fixture according to the same launcher parser; no retail assets.
        (path / name).write_bytes(struct.pack(">4sIII", b"BIGF", 33, 1, 25) + b"x" * 17)

def record(g, z):
    receipt.write_text(json.dumps({"type": "done", "generals": str(g), "zeroHour": str(z)}))
    os.utime(receipt, (2_000_000_000, 2_000_000_000))

def result(code):
    p = subprocess.run([launcher, "--verify-managed-game-copy", str(root), str(receipt)],
                       check=False, capture_output=True, text=True)
    assert p.returncode == code, p
    if code == 0:
        assert [Path(path).resolve() for path in p.stdout.splitlines()] == [base.resolve(), zh.resolve()], p.stdout

g_names = ["INI.big", "W3D.big", "Textures.big", "Maps.big"]
z_names = ["INIZH.big", "W3DZH.big", "TexturesZH.big", "MapsZH.big"]
assets(base, g_names)
assets(zh, z_names)
assets(outside, g_names)
result(1)                             # No provenance.
record(base, zh)
result(0)                             # Download receipt and two valid folders.
record(outside, zh)
result(1)                             # A prefix sibling cannot become deletable.
linked = root / "Alias"
linked.symlink_to(outside, target_is_directory=True)
record(linked, zh)
result(1)                             # A linked external folder cannot become deletable.
record(base, zh)
(base / "Alias.big").symlink_to(outside / "INI.big")
result(1)                             # Never move a folder containing links.
(base / "Alias.big").unlink()
save = zh / "Retain my save.sav"
save.write_text("not launcher data")
os.utime(save, (2_000_000_001, 2_000_000_001))
result(1)                             # Post-download additions must be preserved.
assert save.exists() and (outside / "INI.big").exists()

# Operation Firestorm validation and argv isolation (must pass -mod and omit -imperium-language-pack).
ofs_dir = temp / "OFS" / "OperationFirestorm"
ofs_names = [
    "!OFS_ALPHA_ini.big", "!OFS_ALPHA_art.big", "!OFS_ALPHA_media.big",
    "!OFS_ALPHA_lang_EN.big", "!OFS_ALPHA_Maps.big", "!!OFS_ALPHA_Window_16_9.big",
    "ControlBarHDBaseZH.big", "ControlBarHDEnglishZH.big",
]
assets(ofs_dir, ofs_names)
ru_pack = temp / "Russian.big"
ru_pack.write_bytes(struct.pack(">4sIII", b"BIGF", 33, 1, 25) + b"x" * 17)
p = subprocess.run([launcher, "--verify-ofs", str(base), str(zh), str(ru_pack), str(ofs_dir.parent)],
                   check=True, capture_output=True, text=True)
argv = p.stdout.splitlines()
assert "-mod" in argv and Path(argv[argv.index("-mod") + 1]).resolve() == ofs_dir.resolve(), argv
assert "-imperium-language-pack" not in argv, argv
assert "-win" in argv, argv
print("macOS launcher managed game folder and Operation Firestorm checks passed")
PY
