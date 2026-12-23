#!/usr/bin/env bash
# Installs the APK in an emulator, starts it, and fails if it crashes.
set -euo pipefail
apk=$1
pkg=io.github.tpyp.git_store
mkdir -p screens
# avdmanager and the emulator otherwise disagree about where devices live.
export ANDROID_AVD_HOME="$HOME/avd"
mkdir -p "$ANDROID_AVD_HOME"
trap 'echo "--- emulator.log"; tail -40 emulator.log 2>/dev/null || true' EXIT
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
adb shell am start -W -n "$pkg/.MainActivity"
sleep 20
adb exec-out screencap -p > screens/screen-android.png
adb logcat -d > screens/screen-logcat.txt
if grep -E "FATAL EXCEPTION|E/flutter|E flutter" screens/screen-logcat.txt; then exit 1; fi
adb shell pidof "$pkg"
# The periodic check has to be registered with the system.
adb shell dumpsys jobscheduler | grep -m1 "$pkg" || { echo "no background job"; exit 1; }
adb emu kill || true
