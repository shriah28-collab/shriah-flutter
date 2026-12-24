#!/usr/bin/env bash
# Signs an APK with the one fixed key, so new builds install over old ones.
# The key is stored encrypted (ci-keystore/release.jks.enc + pass.enc). It opens only with the repository
# secret SIGNING_PASS, which a pull request from a fork never receives.
# Usage: ci_sign_apk.sh [in.apk] [out.apk]   |   ci_sign_apk.sh --protect   (encrypts a key saved the old way)
set -euo pipefail
K=ci-keystore; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; umask 077
enc() { openssl enc -aes-256-cbc -pbkdf2 -iter 600000 -salt -pass env:SIGNING_PASS -in "$1" -out "$2"; }
dec() { openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -pass env:SIGNING_PASS -in "$1" -out "$2"; }
if [ "${1:-}" = --protect ]; then
  [ -n "${SIGNING_PASS:-}" ] || { echo "::error::Add the repository secret SIGNING_PASS first"; exit 1; }
  [ -f "$K/release.jks" ] || { echo "nothing to protect"; exit 0; }
  enc "$K/release.jks" "$K/release.jks.enc"; enc "$K/pass.txt" "$K/pass.enc"
  dec "$K/release.jks.enc" "$T/check"; cmp "$T/check" "$K/release.jks"
  rm -f "$K/release.jks" "$K/pass.txt"; echo "signing key is encrypted now"; exit 0
fi
if [ -f "$K/release.jks.enc" ]; then
  [ -n "${SIGNING_PASS:-}" ] || { echo "::error::SIGNING_PASS secret is missing"; exit 1; }
  dec "$K/release.jks.enc" "$T/release.jks"; dec "$K/pass.enc" "$T/pass.txt"
elif [ -f "$K/release.jks" ]; then
  echo "::warning::The signing key is stored without encryption. Add SIGNING_PASS and run 'Protect signing key'."
  cp "$K/release.jks" "$K/pass.txt" "$T/"
else
  # Never make a new key silently: phones would refuse every update signed with it.
  echo "::error::Signing key not found in the cache"; exit 1
fi
pass=$(cat "$T/pass.txt")
BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
IN=${1:-build/app/outputs/flutter-apk/app-release.apk}
OUT=${2:-build/app/outputs/flutter-apk/shriah-erp-signed.apk}
"$BT/zipalign" -f -p 4 "$IN" "$T/aligned.apk"
"$BT/apksigner" sign --ks "$T/release.jks" --ks-pass "pass:$pass" --key-pass "pass:$pass" --ks-key-alias shriah --out "$OUT" "$T/aligned.apk"
"$BT/apksigner" verify "$OUT"
ls -la "$OUT"
