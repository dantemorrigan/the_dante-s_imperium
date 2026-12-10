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
if [[ -n "${IMPERIUM_PRIVATE_ZH_ICON:-}" ]]; then
    # Go ignores .syso inputs in named-file mode. Build a temporary package
    # containing the launcher and its resource object for local use only.
    if [[ -n "${IMPERIUM_VERIFIED_WINDOWS_LAUNCHER:-}" ]]; then
        echo "Choose either a private EA icon or the verified public launcher, not both." >&2
        exit 1
    fi
    rsrc="${IMPERIUM_ICON_RSRC:-rsrc}"
    if ! command -v "$rsrc" >/dev/null 2>&1; then
        echo "The private Windows icon needs rsrc; see docs/HOWTO/PRIVATE_LAUNCHER_ICON.md." >&2
        exit 1
    fi
    icon_work="$(mktemp -d)"
    trap 'rm -rf -- "$icon_work"' EXIT
    python3 "$repo/scripts/tooling/prepare-private-zh-icon.py" windows \
        "$IMPERIUM_PRIVATE_ZH_ICON" "$icon_work/stock.ico"
    "$rsrc" -arch amd64 -ico "$icon_work/stock.ico" -o "$icon_work/launcher_windows_amd64.syso"
    cp "$repo/scripts/build/release/imperium-launch.go" "$icon_work/"
    # Resolve before changing directories, including when output is relative.
    launcher="$(cd "$stage" && pwd)/Play Imperium.exe"
    go_cmd="$(cd "$goroot/bin" && pwd)/go"
    (cd "$icon_work" && GO111MODULE=off GOOS=windows GOARCH=amd64 \
        "$go_cmd" build -p 2 -trimpath -o "$launcher" .)
elif [[ -n "${IMPERIUM_VERIFIED_WINDOWS_LAUNCHER:-}" ]]; then
    cp "$IMPERIUM_VERIFIED_WINDOWS_LAUNCHER" "$stage/Play Imperium.exe"
else
    launcher="$(cd "$stage" && pwd)/Play Imperium.exe"
    go_cmd="$(cd "$goroot/bin" && pwd)/go"
    (cd "$repo/scripts/build/release" && GO111MODULE=off GOOS=windows GOARCH=amd64 \
        "$go_cmd" build -p 2 -trimpath -o "$launcher" .)
fi
release_tag="${IMPERIUM_RELEASE_TAG:-$(git -C "$repo" describe --exact-match --match 'v[0-9]*' "$expected_source" 2>/dev/null || true)}"
if [[ -n "$release_tag" ]]; then
    [[ "$release_tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || { echo "Invalid release tag" >&2; exit 1; }
    printf '%s\n' "$release_tag" > "$stage/IMPERIUM-RELEASE.txt"
fi
mkdir "$stage/fonts"
cp "$repo"/assets/fonts/*.ttf "$repo"/assets/fonts/LICENSE.* "$stage/fonts/"
cp "$repo"/assets/launcher-fonts/{RussoOne-Regular.ttf,LICENSE.russoone} "$stage/fonts/"
cp "$goroot/LICENSE" "$stage/LICENSE-Go.txt"
cat > "$stage/START-HERE.txt" <<'EON'
Extract the entire ZIP, then run Play Imperium.exe.
Choose Download Game to verify and unpack the archive and automatically select both game folders.
You can also select your own original Generals (INI.big) and Zero Hour (INIZH.big) folders.
For Russian, choose the Russian language or download the Russian pack in the launcher.
Нажмите «Скачать игру». Лаунчер проверит и распакует архив и подставит обе папки.
Для русского языка выберите «Русский» или скачайте пакет в лаунчере.
The ZIP contains the engine and launcher. Use a legitimate copy of the original games.
The official GeneralsX QuickMatch pack installs automatically on first launch with Internet.
For friends, use Multiplayer > Online > Custom Match on both platforms.
Launcher updates: use Settings > Updates > Install and restart. Keep this ZIP's files together in a writable folder. Auto-install keeps game data and other files outside the managed package.
Обновления: Настройки > Обновления > Обновить и перезапустить. Распакуйте сборку в отдельную папку с правом записи.
EON
if [[ -n "$release_tag" ]]; then
    python3 - "$stage" <<'PYINV'
import hashlib, json, pathlib, sys
root = pathlib.Path(sys.argv[1])
files = []
for p in sorted(root.rglob('*')):
    if p.is_file():
        with p.open('rb') as f:
            h = hashlib.sha256()
            while chunk := f.read(1024 * 1024):
                h.update(chunk)
        files.append({'name': p.relative_to(root).as_posix(), 'size': p.stat().st_size, 'sha256': h.hexdigest()})
(root / 'IMPERIUM-INSTALL.json').write_text(json.dumps({'version': 1, 'files': files}, indent=2) + '\n')
PYINV
fi
archive="$out/Imperium-Zero-Hour-Windows-x64.zip"
if [[ -n "${IMPERIUM_PRIVATE_ZH_ICON:-}" ]]; then
    archive="$out/Imperium-Zero-Hour-Windows-x64-PRIVATE.zip"
fi
test ! -e "$archive"
(cd "$stage" && /usr/bin/zip -q -r "$archive" .)
unzip -tq "$archive"
shasum -a 256 "$archive"
