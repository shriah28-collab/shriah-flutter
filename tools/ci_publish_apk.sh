#!/usr/bin/env bash
# Offers a new build to the phones. Usage: ci_publish_apk.sh <test|live> <signed fat apk> <build number>
# The channel file and the APK are GitHub release files of this repository, so only the build server
# can write them. TEST and LIVE have separate channels. tools/release.json holds the oldest allowed
# build, the percent of phones that get the new one first, and the note the user reads.
# Going back: put the older commit on main; it is built again with a higher number (Android refuses lower ones).
set -euo pipefail
ENV=$1 APK=$2 BUILD=$3
REPO=${GITHUB_REPOSITORY:-shriah28-collab/shriah-flutter}
TAG="update-$ENV" NAME="ShRiAh-ERP-$ENV-$BUILD-arm64.apk"

cp "$APK" /tmp/upd-in.apk
# Every phone sold in recent years is 64-bit ARM; the full APK stays on the build's own release.
zip -q -d /tmp/upd-in.apk 'lib/armeabi-v7a/*' 'lib/x86_64/*' 'lib/x86/*' 'META-INF/*.SF' 'META-INF/*.RSA' 'META-INF/*.MF' 2>/dev/null || true
bash tools/ci_sign_apk.sh /tmp/upd-in.apk "/tmp/$NAME" >/dev/null

gh release view "$TAG" -R "$REPO" >/dev/null 2>&1 || gh release create "$TAG" -R "$REPO" --prerelease --title "In-app update ($ENV)" --notes "Files read by the app itself. Do not delete."
gh release upload "build-$BUILD" "/tmp/$NAME" -R "$REPO" --clobber
jq -n --argjson b "$BUILD" --arg u "https://github.com/$REPO/releases/download/build-$BUILD/$NAME" --arg c "$(git rev-parse --short HEAD)" \
  --arg h "$(sha256sum "/tmp/$NAME" | cut -d' ' -f1)" --argjson m "$(jq ".min_build_$ENV // 0" tools/release.json)" \
  --argjson r "$(jq ".rollout_$ENV // 100" tools/release.json)" --arg n "$(jq -r '.notes // ""' tools/release.json)" \
  '{build:$b, min_build:$m, rollout:$r, url:$u, sha256:$h, commit:$c, notes:$n}' > /tmp/latest.json
gh release upload "$TAG" /tmp/latest.json -R "$REPO" --clobber
echo "published $ENV build $BUILD"
