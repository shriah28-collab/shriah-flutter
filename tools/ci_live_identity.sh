#!/usr/bin/env bash
# The LIVE app is its own app: own id and name, so it installs next to the TEST app and never replaces it.
# Run after the TEST builds, just before the LIVE build.
set -euo pipefail
GRADLE=android/app/build.gradle.kts
MAN=android/app/src/main/AndroidManifest.xml
sed -i 's/applicationId = "[^"]*"/applicationId = "com.shriahgroup.erp.live"/' "$GRADLE"
sed -i 's/android:label="ShRiAh[^"]*"/android:label="ShRiAh LIVE"/' "$MAN"
grep -q 'com.shriahgroup.erp.live' "$GRADLE" && grep -q 'ShRiAh LIVE' "$MAN"
