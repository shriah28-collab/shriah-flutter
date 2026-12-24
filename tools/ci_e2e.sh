#!/usr/bin/env bash
# Runs inside the emulator step. Results go to e2e-out/; the exit code is the test result.
mkdir -p e2e-out
APK=build/app/outputs/flutter-apk/app-debug.apk
adb logcat -c 2>/dev/null || true
(adb logcat 2>/dev/null | grep --line-buffered -iE "flutter|erp|anr|fatal|lowmemory|killed" > e2e-out/logcat_live.txt) &
# The app or the emulator died: note it and stop instead of waiting for the time limit.
(while sleep 60; do [ -n "$(find e2e-out/e2e_log.txt -mmin +3 2>/dev/null)" ] && { timeout 20 adb shell top -n 1 -b | head -15; timeout 20 adb shell dumpsys meminfo com.shriahgroup.erp.flutter | head -30; } > e2e-out/stuck.txt 2>&1 && { pkill -f 'flutter_tools.snapshot.*drive'; break; }; done) &
timeout 3000 flutter drive --use-application-binary="$APK" --driver=test_driver/integration_test.dart \
  --target=integration_test/app_test.dart --dart-define=SB_ENV=test > e2e-out/e2e_log.txt 2>&1
code=$?
echo "exit=$code" >> e2e-out/e2e_log.txt
# flutter drive can exit 0 even when a test failed; trust the test's own summary too.
grep -q "All tests passed" e2e-out/e2e_log.txt || code=1
adb logcat -d -t 800 2>/dev/null | grep -iE "flutter|exception|error" | tail -300 > e2e-out/logcat.txt || true
tail -600 e2e-out/logcat_live.txt > e2e-out/logcat_tail.txt 2>/dev/null; kill $(jobs -p) 2>/dev/null; rm -f e2e-out/logcat_live.txt
exit $code
