#!/usr/bin/env bash
# Signs the release APK with one fixed key so new builds install over old ones.
# The key lives in the GitHub Actions cache (ci-keystore/). Before giving the app to staff,
# move it to a repository secret so it can never be lost.
set -euo pipefail
mkdir -p ci-keystore
if [ ! -f ci-keystore/release.jks ]; then
  pass=$(openssl rand -hex 16)
  echo "$pass" > ci-keystore/pass.txt
  keytool -genkeypair -keystore ci-keystore/release.jks -storetype JKS -alias shriah -keyalg RSA -keysize 2048 \
    -validity 10000 -storepass "$pass" -keypass "$pass" -dname "CN=ShRiAh Group, O=ShRiAh Group, C=SA" >/dev/null
  echo "new signing key created"
fi
pass=$(cat ci-keystore/pass.txt)
BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
IN=${1:-build/app/outputs/flutter-apk/app-release.apk}
OUT=${2:-build/app/outputs/flutter-apk/shriah-erp-signed.apk}
"$BT/zipalign" -f -p 4 "$IN" /tmp/aligned.apk
"$BT/apksigner" sign --ks ci-keystore/release.jks --ks-pass "pass:$pass" --key-pass "pass:$pass" --ks-key-alias shriah --out "$OUT" /tmp/aligned.apk
"$BT/apksigner" verify "$OUT"
ls -la "$OUT"
