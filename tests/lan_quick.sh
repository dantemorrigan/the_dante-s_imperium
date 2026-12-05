#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
out="$(mktemp -d)"
for map in duel teams; do
 "$GODOT" --headless --path . --script res://tests/lan_quick.gd -- server "$map" >"$out/host-$map" 2>&1 &
 pid=$!
 sleep 1
 "$GODOT" --headless --path . --script res://tests/lan_quick.gd -- guest "$map" >"$out/guest-$map" 2>&1 &
 guest=$!
 status=0
 wait "$guest" || status=1
 wait "$pid" || status=1
 cat "$out/host-$map" "$out/guest-$map"
 [ "$status" -eq 0 ] || exit 1
done
