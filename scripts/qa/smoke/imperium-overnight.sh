#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../../.."
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cxx="${CXX:-c++}"

for spec in direct-ipv4 direct-match-handshake quickmatch-request-status network-room-subscription android-touch-gestures android-mobile-hud android-mobile-menu; do
  "$cxx" -std=c++17 -pthread -Wall -Wextra -Werror -pedantic \
    -I Core/GameEngine/Include -I Core/GameEngineDevice/Include -I GeneralsMD/Code/GameEngine/Include \
    "scripts/qa/smoke/$spec.cpp" -o "$work/$spec"
  "$work/$spec"
  printf 'PASS %s\n' "$spec"
done

"$cxx" -std=c++17 -O2 -Wall -Wextra -Werror -pedantic -I Core/GameEngine/Include \
  scripts/qa/perf/partition_contact_buckets.cpp -o "$work/partition-contact-buckets"
"$work/partition-contact-buckets"
python3 -m unittest discover -s scripts/qa -p 'test_*.py'
