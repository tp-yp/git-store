#!/usr/bin/env bash
# Installs the APK in an emulator, starts it, and fails if it crashes.
set -euo pipefail
apk=$1
pkg=io.github.tpyp.git_store
mkdir -p screens
# avdmanager and the emulator otherwise disagree about where devices live.
export ANDROID_AVD_HOME="$HOME/avd"
mkdir -p "$ANDROID_AVD_HOME"
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
image='system-images;android-35;google_apis;x86_64'
(yes || true) | sdkmanager --licenses >/dev/null || true
sdkmanager emulator platform-tools "$image" >/dev/null
echo no | avdmanager create avd -n smoke -k "$image" -d pixel_6 >/dev/null
emulator -avd smoke -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect >emulator.log 2>&1 &
timeout 300 adb wait-for-device
timeout 300 bash -c 'until [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d "\r")" = 1 ]; do sleep 3; done'
sleep 10
adb install "$apk"
adb shell pm grant "$pkg" android.permission.POST_NOTIFICATIONS
adb logcat -c

shot() { adb exec-out screencap -p > "screens/screen-android-$1.png"; }
finish() {
  shot last || true
  adb logcat -d > screens/screen-logcat.txt || true
  echo "--- emulator.log"; tail -15 emulator.log || true
}
trap finish EXIT

# Prints the centre of the element with a line of text starting with $1. Flutter
# joins the texts of neighbouring labels into one, a line for each.
find_label() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || return 1
  adb exec-out cat /sdcard/ui.xml | python3 -c '
import re, sys, xml.etree.ElementTree as E
for n in E.fromstring(sys.stdin.buffer.read()).iter("node"):
    label = n.get("content-desc") or n.get("text") or ""
    if any(line.startswith(sys.argv[1]) for line in label.splitlines()):
        x1, y1, x2, y2 = map(int, re.findall(r"\d+", n.get("bounds")))
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
else:
    sys.exit(1)' "$1"
}
wait_label() { # label, seconds
  local end=$((SECONDS + $2))
  until find_label "$1"; do
    [ $SECONDS -lt $end ] || { echo "Never saw: $1" >&2; return 1; }
    sleep 2
  done
}
tap() {
  local at
  at=$(wait_label "$1" "${2:-30}")
  # shellcheck disable=SC2086
  adb shell input tap $at
  sleep 2
}

adb shell am start -W -n "$pkg/.MainActivity"
wait_label 'הוספת מאגר' 60
shot 1-start
adb shell dumpsys jobscheduler "$pkg" | grep -m1 'SystemJobService' # the periodic check

# Add a real repository, with automatic downloads.
tap 'הוספת מאגר'
sleep 5
adb shell input text 'gsantner/markor'
sleep 8 # a slow emulator is still typing
adb shell input keyevent 66
wait_label 'הורדה אוטומטית' 40
shot 2-found
tap 'הורדה אוטומטית'
adb shell input swipe 540 1800 540 700 300
sleep 1
at=$(adb shell uiautomator dump /sdcard/ui.xml >/dev/null; adb exec-out cat /sdcard/ui.xml | python3 -c '
import re, sys, xml.etree.ElementTree as E
for n in E.fromstring(sys.stdin.buffer.read()).iter("node"):
    if n.get("content-desc") == "הוספה":
        a = list(map(int, re.findall(r"\d+", n.get("bounds"))))
        print((a[0] + a[2]) // 2, (a[1] + a[3]) // 2)')
# shellcheck disable=SC2086
adb shell input tap $at

# The system's worker downloads it and leaves a notification.
wait_label 'התקנה' 180
shot 3-downloaded
adb shell dumpsys notification --noredact | grep -m1 "pkg=$pkg" || { echo 'No notification'; exit 1; }

# Hand it to the system installer and see that the app notices the result.
adb shell appops set "$pkg" REQUEST_INSTALL_PACKAGES allow
tap 'התקנה'
sleep 4
shot 4-installer
at=$(wait_label 'Install' 20)
# shellcheck disable=SC2086
adb shell input tap $at
timeout 90 bash -c 'until adb shell pm list packages | grep -q net.gsantner.markor; do sleep 2; done'
tap 'Done'
wait_label 'מעודכן' 30
shot 5-installed

adb logcat -d > screens/screen-logcat.txt
if grep -E "FATAL EXCEPTION|E/flutter|E flutter|Notifications are unavailable" screens/screen-logcat.txt; then exit 1; fi
echo 'Start, add, background download, notification and install: OK'
