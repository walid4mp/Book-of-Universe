#!/usr/bin/env bash
# Installs the release APK on the running emulator and checks that it starts and survives a deep link.
set -euo pipefail
PKG=com.kawn.library; mkdir -p smoke
adb install -r "$(find dist -name '*.apk')"
adb logcat -c
check() {
  adb exec-out screencap -p > "smoke/$1.png"
  adb logcat -d > "smoke/$1.log"
  if grep -E "FATAL EXCEPTION|E/flutter|E flutter" "smoke/$1.log"; then grep -E "AndroidRuntime|flutter" "smoke/$1.log" | cut -c1-300 | head -80; echo "::error::Errors after $1"; exit 1; fi
  adb shell pidof $PKG > /dev/null || { echo "::error::The app is not running after $1"; exit 1; }
  adb shell uiautomator dump /sdcard/ui.xml > /dev/null 2>&1 || true
  echo "$1 shows:"; adb exec-out cat /sdcard/ui.xml | grep -oE '(text|content-desc|hint)="[^"]+"' | sort -u | head -20 || true
}
adb shell am start -W -n $PKG/.MainActivity
sleep 20; check start
adb shell am start -W -a android.intent.action.VIEW -d "com.kawn.library://book/22222222-2222-4222-8222-222222222222" $PKG
sleep 5; check deep-link
adb shell input keyevent KEYCODE_HOME; sleep 2
adb shell am start -W -n $PKG/.MainActivity; sleep 4; check resume
