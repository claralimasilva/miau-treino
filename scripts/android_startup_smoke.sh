#!/usr/bin/env bash
set -euo pipefail
package=com.clara.miautreino
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb logcat -c
collect() { adb logcat -d -v threadtime > android-startup.log || true; }
trap collect EXIT
adb shell am start -W -n "$package/.MainActivity"
sleep 15
check_alive() {
  adb shell pidof "$package" | grep -Eq '[0-9]+'
  adb shell dumpsys activity activities | grep -E 'topResumedActivity|mResumedActivity' | grep -F "$package"
}
check_alive
adb shell input keyevent KEYCODE_HOME
sleep 2
adb shell am start -W -n "$package/.MainActivity"
sleep 5
check_alive
collect
# Reject an AndroidRuntime fatal exception from this app, even after a restart.
if grep -E 'AndroidRuntime.*Process: com\.clara\.miautreino(,|:)' android-startup.log; then
  echo 'Application crash detected during smoke test.'
  exit 1
fi
echo 'Release APK remained alive and resumed on API 34.'
