#!/bin/bash
# Compile the native graphical launcher into an existing .app staging directory.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${1:?Usage: build-zh-launcher.sh path-to-App.app}"
dst="$1/Contents/MacOS"
test -x "$dst/run.sh"
root="$(cd "$script_dir/../../.." && pwd)"
fonts="$dst/../Resources/fonts"
mkdir -p "$fonts"
cp "$root"/assets/fonts/{arial.ttf,arialbold.ttf,couriernew.ttf,LICENSE.liberation} "$fonts/"
cp "$root"/assets/launcher-fonts/{RussoOne-Regular.ttf,LICENSE.russoone} "$fonts/"
cp "$root/scripts/build/release/imperium-launcher-backdrop.png" "$dst/../Resources/"
xcrun swiftc -parse-as-library -O -target arm64-apple-macos15.0 \
    "$script_dir/ImperiumLauncher.swift" "$script_dir/ImperiumUpdates.swift" \
    "$script_dir/ImperiumUpdateInstall.swift" -o "$dst/ImperiumLauncher"
if [[ -n "${IMPERIUM_RELEASE_TAG:-}" ]]; then
    if [[ ! "$IMPERIUM_RELEASE_TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9.-]+)?$ ]]; then
        echo "IMPERIUM_RELEASE_TAG must be a version tag (for example v1.2.0 or v1.2.0-pre.3)." >&2
        exit 1
    fi
    printf '%s\n' "$IMPERIUM_RELEASE_TAG" > "$dst/../Resources/ImperiumReleaseTag.txt"
fi
release_dir="$script_dir/../release"
CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 "${GO:-go}" build -trimpath \
    -o "$dst/ImperiumGameDownloader" "$release_dir/imperium-launch.go"
CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 "${GO:-go}" build -trimpath \
    -o "$dst/ImperiumUpdateExtract" "$script_dir/imperium-update-extract.go"
go_root="$("${GO:-go}" env GOROOT)"
if [[ -f "$go_root/LICENSE" ]]; then
    cp "$go_root/LICENSE" "$dst/../Resources/LICENSE-Go.txt"
elif [[ -f "$(dirname "$go_root")/LICENSE" ]]; then
    cp "$(dirname "$go_root")/LICENSE" "$dst/../Resources/LICENSE-Go.txt"
fi
# Private local builds only. Do not redistribute an EA-branded variant.
if [[ -n "${IMPERIUM_PRIVATE_ZH_ICON:-}" ]]; then
    python3 "$script_dir/../../tooling/prepare-private-zh-icon.py" macos \
        "$IMPERIUM_PRIVATE_ZH_ICON" "$dst/../Resources/imperium-zh.icns"
fi
