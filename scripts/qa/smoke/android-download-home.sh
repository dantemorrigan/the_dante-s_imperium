#!/usr/bin/env bash
# Real-device smoke. Start the download in the launcher before invoking this.
set -euo pipefail

adb="${ADB:-adb}"
package="io.github.dantemorrigan.imperium"
delay="${IMPERIUM_BACKGROUND_TEST_SECONDS:-10}"
case "$delay" in ''|*[!0-9]*) echo "Background time must be a positive integer." >&2; exit 2;; esac
if ((delay < 1)); then echo "Background time must be positive." >&2; exit 2; fi

foreground_pid() {
    "$adb" shell dumpsys activity services "$package/.GameDownloadService"         | awk '/app=ProcessRecord\{/ {sub(/^.*ProcessRecord\{[^ ]+ /, ""); sub(/:.*/, ""); pid=$0}
               /isForeground=true/ {foreground=1}
               END {if (foreground && pid ~ /^[0-9]+$/) print pid}'
}

before="$(foreground_pid)"
if [[ -z "$before" ]]; then
    echo "No foreground download. Start a game download and dismiss the notification permission prompt first." >&2
    exit 2
fi
"$adb" shell input keyevent KEYCODE_HOME
sleep "$delay"
after="$(foreground_pid)"
"$adb" shell am start -W -n "$package/.SetupActivity"
if [[ "$before" != "$after" ]]; then
    echo "The original foreground service is no longer active. If the download already finished, rerun earlier during a download." >&2
    exit 1
fi
echo "PASS: same foreground downloader process stayed active with the launcher backgrounded."
