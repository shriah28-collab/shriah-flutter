#!/usr/bin/env bash
# Runs inside the emulator step. Never fails the job; results go to e2e-out/.
mkdir -p e2e-out
APK=build/app/outputs/flutter-apk/app-debug.apk
timeout 1300 flutter drive --use-application-binary="$APK" --driver=test_driver/integration_test.dart \
  --target=integration_test/app_test.dart --dart-define=SB_ENV=test > e2e-out/e2e_log.txt 2>&1
echo "exit=$?" >> e2e-out/e2e_log.txt
adb logcat -d -t 800 2>/dev/null | grep -iE "flutter|exception|error" | tail -300 > e2e-out/logcat.txt || true
exit 0
