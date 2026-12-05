#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
GODOT="${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}"
out="$(mktemp -d)"
pids=""
cleanup() {
  for p in $pids; do kill "$p" 2>/dev/null || true; done
  echo "Logs: $out"
}
trap cleanup EXIT
"$GODOT" --headless --path . -- --smoke=host >"$out/host" 2>&1 &
host=$!
pids="$host"
sleep 1
for n in 1 2 3; do
  "$GODOT" --headless --path . -- --smoke=client$n >"$out/client$n" 2>&1 &
  pids="$pids $!"
done
sleep 6
"$GODOT" --headless --path . -- --smoke=late >"$out/late" 2>&1 &
pids="$pids $!"
ok=0
for p in $pids; do wait "$p" || ok=1; done
cat "$out"/host "$out"/client* "$out"/late
if grep -E 'ERROR:|Parse Error|above the MTU' "$out"/host "$out"/client* "$out"/late; then exit 1; fi
grep -q 'SMOKE FOUR_SEATS' "$out/host"
grep -q 'SMOKE SERVER_ACCEPTED_THREE_CLIENT_COMMANDS' "$out/host"
grep -q 'SMOKE DISCONNECT_BECOMES_BOT' "$out/host"
for n in 1 2 3; do grep -q 'SMOKE CLIENT_SYNC' "$out/client$n"; done
grep -q 'SMOKE LATE_JOIN_SYNC' "$out/late"
exit "$ok"
