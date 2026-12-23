#!/usr/bin/env bash
# On an emulator: the release build starts, updates over an earlier one without losing
# anything, and every plugin still works after R8 has removed what looks unused.
set -euo pipefail
APP=com.mybike.my_bike
why() {
  adb logcat -d -b all > "out/$1.log" || true
  echo "$1: $2"
  adb logcat -d -b crash | tail -120 || true
  adb shell dumpsys activity exit-info "$APP" | head -40 || true
  grep -E "$APP|AndroidRuntime|flutter|DEBUG  |libc    " "out/$1.log" | tail -120 || true
  exit 1
}
# What every process of the app wrote, also one that has died. Android's own apps
# write such errors too, and those say nothing about this one.
ours() {
  awk -v app="$APP" '
    NR == FNR { if (match($0, /am_proc_start: \[[0-9]+,[0-9]+,[0-9]+,/)) { split(substr($0, RSTART, RLENGTH), a, ","); if (index($0, "," app ",") || index($0, "," app ":")) pid[a[2]] = 1 } next }
    $3 in pid { print; n++ }
    END { exit n ? 0 : 1 }' "$1" "$1"
}
alive() {
  sleep 12
  adb shell pidof "$APP" > /dev/null || why "$1" "the app is not running"
  adb logcat -d -b all > out/now.log
  ours out/now.log > out/ours.log || why "$1" "no process of the app is in the log"
  if grep -E "FATAL EXCEPTION|Fatal signal|ClassNotFoundException|NoSuchMethodError|MissingPluginException" out/ours.log; then why "$1" "errors"; fi
  adb exec-out screencap -p > "out/$1.png"
}
start() { adb logcat -c; adb shell am start -W -n "$APP/.MainActivity" | grep -E "TotalTime|Status"; }

adb install -r out/first.apk
start; alive first
installed() { adb shell dumpsys package "$APP" | grep -m1 "$1" | tr -d ' \r'; }
before=$(installed firstInstallTime)
adb install -r out/universal.apk
start; alive upgraded
[ "$(installed versionCode= | grep -o 'versionCode=[0-9]*')" = "versionCode=2" ]
[ "$(installed firstInstallTime)" = "$before" ] || { echo "the data was not kept"; exit 1; }
# Android itself refuses to go back.
if adb install -r out/first.apk 2>&1 | grep -q Success; then echo "an older build went over a newer one"; exit 1; fi
for i in 1 2 3; do adb shell am force-stop "$APP"; start; done
adb shell dumpsys meminfo "$APP" | grep -E "TOTAL PSS|TOTAL RSS" || true
adb uninstall "$APP"

# The same release code with the plugin tests in it. They write what they find to the log.
adb install -r out/plugins.apk
start
for i in $(seq 1 60); do
  adb logcat -d -s flutter > out/plugins.log
  grep -qE "All tests passed|Some tests failed" out/plugins.log && break
  sleep 3
done
grep -vE "^-----" out/plugins.log | tail -60
grep -q "All tests passed" out/plugins.log || why plugins "a plugin did not work"
