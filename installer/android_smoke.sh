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
adb logcat -c

shot() { adb exec-out screencap -p > "screens/screen-android-$1.png"; }
finish() {
  shot last || true
  adb logcat -d > screens/screen-logcat.txt || true
  echo "--- emulator.log"; tail -15 emulator.log || true
}
trap finish EXIT

# Prints the centre of the element labelled $1, or else of one that has it as
# whole words: Flutter joins the texts of neighbouring labels into one.
find_label() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || return 1
  adb exec-out cat /sdcard/ui.xml | python3 -c '
import re, sys, xml.etree.ElementTree as E
want = sys.argv[1]
# Flutter wraps right-to-left text in invisible direction marks.
clean = lambda t: re.sub("[\u200e\u200f\u202a-\u202e\u2066-\u2069]", "", t)
nodes = [(clean(n.get("content-desc") or n.get("text") or ""), n) for n in E.fromstring(sys.stdin.buffer.read()).iter("node")]
hits = [n for label, n in nodes if label == want]
hits += [n for label, n in nodes if re.search(r"(?<!\S)" + re.escape(want) + r"(?!\S)", label, re.I)]
if not hits:
    sys.exit(1)
x1, y1, x2, y2 = map(int, re.findall(r"\d+", hits[0].get("bounds")))
print((x1 + x2) // 2, (y1 + y2) // 2)' "$1"
}
wait_label() { # label, seconds
  local end=$((SECONDS + $2))
  until find_label "$1"; do
    [ $SECONDS -lt $end ] || {
      echo "Never saw: $1. On screen:" >&2
      adb exec-out cat /sdcard/ui.xml | grep -oE '(text|content-desc)="[^"]+"' >&2 || true
      return 1
    }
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
for _ in 1 2 3; do # the emulator's network is not always up yet
  wait_label 'הורדה אוטומטית' 30 && break
  tap 'חיפוש'
done
wait_label 'הורדה אוטומטית' 40
shot 2-found
tap 'הורדה אוטומטית'
adb shell input swipe 540 1800 540 700 300
sleep 1
tap 'הוספה'

# The app explains, then the system asks for both permissions.
wait_label 'כדי שהבדיקה תפעל ברקע' 20
shot 2b-explain
tap 'המשך'
wait_label 'Allow' 20
shot 2c-notifications
tap 'Allow'
wait_label 'Allow' 20
shot 2d-battery
tap 'Allow'
adb shell dumpsys deviceidle whitelist | grep "$pkg" || { echo 'Still battery restricted'; exit 1; }

# The system's worker downloads it.
wait_label 'ירד ומוכן' 180
shot 3-downloaded
# A small file can finish before the permission is given, and then there is
# nothing to show, so this is only reported.
adb shell dumpsys notification --noredact | grep -m1 "pkg=$pkg" || echo 'No notification: downloaded before the permission was given'

version() { adb shell dumpsys package net.gsantner.markor | grep -m1 versionCode | grep -oE 'versionCode=[0-9]+'; }
confirm() { # the system's own button
  local at
  at=$(wait_label "$1" 40)
  # shellcheck disable=SC2086
  adb shell input tap $at
}

# Install through the system and see that the app notices the result.
adb shell appops set "$pkg" REQUEST_INSTALL_PACKAGES allow
tap 'התקנה'
wait_label 'Install' 40
shot 4-installer
confirm 'Install'
wait_label 'מעודכן' 90
shot 5-installed
newest=$(version)

# Go back to an earlier release: Android wants the newer one removed first.
tap 'כל הגרסאות'
wait_label 'הורדה' 40
shot 5a-releases
tap 'הורדה'
tap 'התקנה' 120
wait_label 'מותקנת גרסה חדשה יותר' 20
shot 5a-older
tap 'הסרת האפליקציה'
confirm 'OK'
timeout 60 bash -c 'while adb shell pm list packages | grep -q net.gsantner.markor; do sleep 2; done'
sleep 3
tap 'התקנה' 40
confirm 'Install'
wait_label 'מותקנת' 90
older=$(version)
echo "Went back from $newest to $older"
[ "$newest" != "$older" ]
adb shell input keyevent BACK
wait_label 'עדכון זמין' 20
shot 5a-behind

# With automatic installation on, the update arrives without any question.
tap 'התקנה אוטומטית'
wait_label 'מעודכן' 180 || { adb logcat -d | grep -E 'GitStore|PackageInstaller' | tail -20; exit 1; }
[ "$(version)" = "$newest" ]
echo 'Automatic installation: OK'
shot 5a-automatic

# Translate the notes on the phone itself.
adb shell input swipe 540 1900 540 1250 600
sleep 1
tap 'תרגום לעברית'
wait_label 'הצגת המקור' 180 || { adb logcat -d | grep -A25 'W GitStore'; exit 1; }
shot 5b-translated
adb exec-out cat /sdcard/ui.xml | grep -oE 'content-desc="[^"]+"' | cut -c1-400
adb shell input swipe 540 1250 540 1900 600

# With the app closed and its process gone, the system must still run the check.
adb shell input keyevent HOME
sleep 3
adb root && adb wait-for-device
pid=$(adb shell pidof "$pkg" | tr -d '\r')
adb shell "kill -9 $pid" # `am kill` spares a process that was just in use
sleep 2
if adb shell pidof "$pkg"; then echo 'The process did not end'; exit 1; fi
adb shell settings put global auto_time 0
adb shell "date @$(($(adb shell date +%s | tr -d '\r') + 7 * 3600))" # past the 6 hour interval
adb logcat -c
job=$(adb shell dumpsys jobscheduler "$pkg" | grep -oE 'JOB androidx.work.systemjobscheduler:[^ ]+/[0-9]+' | head -1 | grep -oE '[0-9]+$')
adb shell cmd jobscheduler run -f -n androidx.work.systemjobscheduler "$pkg" "$job"
timeout 90 bash -c 'until adb logcat -d | grep -E "WM-WorkerWrapper.*Worker result SUCCESS.*fluttercommunity"; do sleep 3; done' || {
  adb logcat -d | grep -E "WM-|flutter|git_store" | tail -60
  exit 1
}
echo 'Check with the app closed: OK'
adb shell am start -W -n "$pkg/.MainActivity"
tap 'הגדרות'
wait_label 'הבדיקה האחרונה ברקע' 20
shot 6-settings

# Save the list with the system's file screen, and load it back.
for _ in 1 2 3; do adb shell input swipe 540 1900 540 500 200; sleep 1; done
tap 'שמירה לקובץ'
sleep 3
shot 6a-save
tap 'Save' 40
wait_label 'הרשימה נשמרה' 20
adb shell 'cat /sdcard/*/gitstore-list.json' | grep 'gsantner/markor'
sleep 4 # the message covers the buttons
tap 'טעינה מקובץ'
sleep 3
tap 'gitstore-list.json' 40
wait_label 'לא נוספו מאגרים' 30 # it is on the list already
shot 6b-loaded
echo 'Save and load the list: OK'

adb logcat -d > screens/screen-logcat.txt
if grep -E "FATAL EXCEPTION|E/flutter|E flutter|Notifications are unavailable" screens/screen-logcat.txt; then exit 1; fi
echo 'Start, add, background download, notification and install: OK'
