#!/usr/bin/env bash
# Runs inside the emulator step. Results go to e2e-out/; the exit code is the test result.
mkdir -p e2e-out
APK=build/app/outputs/flutter-apk/app-debug.apk
timeout 1300 flutter drive --use-application-binary="$APK" --driver=test_driver/integration_test.dart \
  --target=integration_test/app_test.dart --dart-define=SB_ENV=test > e2e-out/e2e_log.txt 2>&1
code=$?
echo "exit=$code" >> e2e-out/e2e_log.txt
# flutter drive can exit 0 even when a test failed; trust the test's own summary too.
grep -q "All tests passed" e2e-out/e2e_log.txt || code=1
adb logcat -d -t 800 2>/dev/null | grep -iE "flutter|exception|error" | tail -300 > e2e-out/logcat.txt || true
exit $code
