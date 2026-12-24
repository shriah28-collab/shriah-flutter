#!/usr/bin/env bash
# For phones that still have a build from before the GitHub update channel (tools/ci_publish_apk.sh):
# those look for updates in the old bucket. Delete this file and its workflow step once every phone has moved.
# Usage: ci_publish_legacy.sh <test|live> <signed fat apk> <build number>
# Only the 64-bit ARM libraries are kept: the full APK is over the 50 MB storage limit,
# Uploads as the test admin (E2E_ACCOUNTS secret); a storage policy lets only admins write there.
set -euo pipefail
ENV=$1 APK=$2 BUILD=$3
SB=https://fauqsskztslvkvheubzh.supabase.co
ANON='eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZhdXFzc2t6dHNsdmt2aGV1YnpoIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYzMTg5MzksImV4cCI6MjExMTg5NDkzOX0.LCpjydo1bUpCYmcIIDx_T9-L6NrlHhWCBDF59zw8Qng'

pw=$(printf '%s' "${E2E_ACCOUNTS:-}" | tr ',' '\n' | sed -n 's/^admin://p' | head -1)
[ -n "$pw" ] || { echo "no admin account in E2E_ACCOUNTS"; exit 1; }
th=$(curl -sf -X POST "$SB/functions/v1/flutter-login" -H "apikey: $ANON" -H "Authorization: Bearer $ANON" -H 'Content-Type: application/json' \
  -d "$(jq -n --arg p "$pw" '{identifier:"admin",password:$p}')" | jq -r '.token_hash // empty')
[ -n "$th" ] || { echo "login failed"; exit 1; }
tok=$(curl -sf -X POST "$SB/auth/v1/verify" -H "apikey: $ANON" -H 'Content-Type: application/json' \
  -d "$(jq -n --arg t "$th" '{type:"magiclink",token_hash:$t}')" | jq -r '.access_token // empty')
[ -n "$tok" ] || { echo "token failed"; exit 1; }

cp "$APK" /tmp/upd-in.apk
zip -q -d /tmp/upd-in.apk 'lib/armeabi-v7a/*' 'lib/x86_64/*' 'lib/x86/*' 'META-INF/*.SF' 'META-INF/*.RSA' 'META-INF/*.MF' 2>/dev/null || true
bash tools/ci_sign_apk.sh /tmp/upd-in.apk /tmp/upd-out.apk >/dev/null
ls -la /tmp/upd-out.apk

name="ShRiAh-ERP-$ENV-$BUILD.apk"
up() { # path content-type file
  curl -sf -X POST "$SB/storage/v1/object/apk/$1" -H "Authorization: Bearer $tok" -H "apikey: $ANON" \
    -H "x-upsert: true" -H "cache-control: max-age=30" -H "Content-Type: $2" --data-binary "@$3" >/dev/null
}
up "$ENV/$name" application/vnd.android.package-archive /tmp/upd-out.apk
jq -n --argjson b "$BUILD" --arg u "$SB/storage/v1/object/public/apk/$ENV/$name" --arg s "$(git rev-parse --short HEAD)" \
  --arg m "$(git log -1 --format=%s | head -c 200)" '{build:$b, url:$u, commit:$s, notes:$m}' > /tmp/latest.json
up "$ENV/latest.json" application/json /tmp/latest.json
echo "published $ENV build $BUILD"
