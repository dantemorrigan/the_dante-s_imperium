#!/bin/bash
# Inputs: CI engine artifact ZIP, output directory, Go compiler directory,
# expected engine source commit (optional for the original playtest).
# Run on the release assembly machine. The Windows runtime stays data-only
# until the player selects an installed copy of the original games.
set -euo pipefail
artifact="$1"
out="$2"
goroot="$3"
expected_source="${4:-a3013b7}"
repo="$(cd "$(dirname "$0")/../../.." && pwd)"
stage="$(mktemp -d "$out/windows-staging.XXXXXX")"
python3 - "$artifact" "$stage" <<'PY'
import pathlib, re, sys, zipfile
dst = pathlib.Path(sys.argv[2])
with zipfile.ZipFile(sys.argv[1]) as z:
    files = z.namelist()
    permitted = {"GeneralsXZH.exe", "generalsx.big", "LICENSE.md",
                 "README-PLAYTEST.txt", "SOURCE_SHA.txt", "SHA256SUMS.txt"}
    assert len(set(f.casefold() for f in files)) == len(files), "duplicate entry"
    assert {"GeneralsXZH.exe", "generalsx.big", "SOURCE_SHA.txt"} <= set(files)
    assert all(f in permitted or re.fullmatch(r"[\w.+-]+\.dll", f) for f in files)
    assert z.testzip() is None
    z.extractall(dst)
PY
test "$(tr -d '\r\n' < "$stage/SOURCE_SHA.txt")" = "$(git -C "$repo" rev-parse --verify "${expected_source}^{commit}")"
export GOTOOLCHAIN=local CGO_ENABLED=0
GOOS=windows GOARCH=amd64 "$goroot/bin/go" build -p 2 -trimpath -o "$stage/Play Imperium.exe" "$repo/scripts/build/release/imperium-launch.go"
mkdir "$stage/fonts"
cp "$repo"/assets/fonts/*.ttf "$repo"/assets/fonts/LICENSE.* "$stage/fonts/"
cp "$goroot/LICENSE" "$stage/LICENSE-Go.txt"
cat > "$stage/START-HERE.txt" <<'EON'
Extract the entire ZIP, then run Play Imperium.exe.
In the launcher, select your own original Generals (INI.big) and Zero Hour (INIZH.big) folders.
The launcher and game languages can be chosen independently. Russian game text requires your own Zero Hour .big language pack.
Язык лаунчера и игры выбираются отдельно. Для русского языка в игре укажите свой пакет .big для Zero Hour.
Original EA game data is not bundled. Both games must already be installed.
The official GeneralsX QuickMatch pack installs automatically on first launch with Internet.
For friends, use Multiplayer > Online > Custom Match on both platforms.
Experimental pre-release: Internet crossplay between Mac and Windows is not yet playtested.
EON
archive="$out/Imperium-Zero-Hour-Windows-x64.zip"
test ! -e "$archive"
(cd "$stage" && /usr/bin/zip -q -r "$archive" .)
unzip -tq "$archive"
shasum -a 256 "$archive"
