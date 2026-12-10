#!/usr/bin/env python3
"""Reject DXVK binaries that cannot find SDL in the Android APK."""

from pathlib import Path
import sys


def has_android_sdl_name(payload: bytes) -> bool:
    return b"\0libSDL3.so\0" in payload and b"\0libSDL3.so.0\0" not in payload


def main(path: Path) -> int:
    try:
        payload = path.read_bytes()
    except OSError as error:
        print(f"Cannot inspect {path}: {error}", file=sys.stderr)
        return 2
    if not has_android_sdl_name(payload):
        print(
            "DXVK SDL3 WSI does not target libSDL3.so. Rebuild DXVK with "
            "scripts/build/android/dxvk-android-arm64.patch; do not use the "
            "Linux-style libSDL3.so.0 loader in an APK.",
            file=sys.stderr,
        )
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1])))
