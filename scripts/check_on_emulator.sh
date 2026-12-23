#!/usr/bin/env bash
# On an emulator: the release build starts, updates over an earlier one without losing
# anything, and every plugin still works after R8 has removed what looks unused.
set -euo pipefail
APP=com.mybike.my_bike
alive() {
  sleep 12
  adb shell pidof "$APP" > /dev/null || { adb logcat -d -t 400 | grep -E "FATAL|AndroidRuntime|flutter" || true; echo "$1: the app is not running"; exit 1; }
  if adb logcat -d | grep -E "FATAL EXCEPTION|ClassNotFoundException|NoSuchMethodError|MissingPluginException"; then echo "$1: errors"; exit 1; fi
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

cd flutter_app
flutter drive --release --driver=test_driver/integration_test.dart --use-application-binary=../out/plugins.apk --target=integration_test/plugins_test.dart -d emulator-5554
