#!/bin/zsh
set -e
cd -- "${0:A:h}"
game="${GODOT_BIN:-/Applications/Godot.app/Contents/MacOS/Godot}"
if [[ ! -x "$game" ]]; then
 print -u2 "Godot не найден: $game"
 exit 1
fi
exec "$game" --path "$PWD" --fullscreen
