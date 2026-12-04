#!/usr/bin/env bash
# Runs inside the emulator step. Never fails the job; results go to e2e-out/.
mkdir -p e2e-out
timeout 1200 flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart \
  --dart-define=SB_ENV=test 2>&1 | tail -400 > e2e-out/e2e_log.txt
echo "exit=${PIPESTATUS[0]}" >> e2e-out/e2e_log.txt
adb logcat -d -t 600 2>/dev/null | grep -iE "flutter|exception|error" | tail -200 > e2e-out/logcat.txt || true
exit 0
