#!/usr/bin/env bash
# Install a packaged Imperium build locally and update its stable Finder entry.
set -euo pipefail

if [[ $# != 1 ]]; then
    echo "Usage: $0 '/path/to/Imperium Zero Hour.app'" >&2
    exit 2
fi
package="${1%/}"
revision_file="$package/Contents/Resources/ENGINE_SOURCE_SHA.txt"
engine="$package/Contents/Resources/bin/GeneralsXZH"
if [[ ! -x "$engine" || ! -f "$revision_file" ]]; then
    echo "Expected a packaged Imperium app with its engine revision file." >&2
    exit 1
fi
revision="$(tr -d '\r\n' < "$revision_file")"
if [[ ! "$revision" =~ ^[0-9a-f]{40}$ ]]; then
    echo "The engine revision file must contain the full Git SHA." >&2
    exit 1
fi
/usr/bin/codesign --verify --deep --strict "$package"

applications="${IMPERIUM_MAC_APPLICATIONS_DIR:-$HOME/Applications}"
build_store="${IMPERIUM_MAC_BUILD_STORE:-$HOME/Library/Application Support/Imperium Zero Hour/Builds}"
latest="$applications/Imperium Zero Hour Latest.app"
installed="$build_store/$revision/Imperium Zero Hour.app"
if [[ -e "$latest" && ! -L "$latest" ]]; then
    echo "The Finder destination already exists and is not a symbolic link." >&2
    exit 1
fi

mkdir -p "$applications" "$build_store/$revision"
if [[ ! -d "$installed" ]]; then
    # Stage in the same directory so an interrupted copy never appears in Finder.
    stage="$(mktemp -d "$build_store/$revision/.stage.XXXXXX")"
    trap 'test ! -d "$stage" || rm -r -- "$stage"' EXIT
    /usr/bin/ditto "$package" "$stage/Imperium Zero Hour.app"
    /usr/bin/codesign --verify --deep --strict "$stage/Imperium Zero Hour.app"
    mv "$stage/Imperium Zero Hour.app" "$installed"
    rmdir "$stage"
fi
/usr/bin/codesign --verify --deep --strict "$installed"
python3 - "$installed" "$latest" <<'PY'
import os
from pathlib import Path
import tempfile
import sys

installed, latest = map(Path, sys.argv[1:])
with tempfile.TemporaryDirectory(prefix=".imperium-link.", dir=latest.parent) as tmp:
    staged = Path(tmp) / latest.name
    staged.symlink_to(installed.resolve(strict=True), target_is_directory=True)
    os.replace(staged, latest)
print(latest)
PY
