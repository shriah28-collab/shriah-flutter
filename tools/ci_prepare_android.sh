#!/usr/bin/env bash
# Generates the android/ folder in CI and applies our settings, so the repo only holds Dart code.
set -euo pipefail

if [ ! -d android ]; then
  flutter create --platforms=android --org com.shriahgroup --project-name shriah_erp . >/dev/null
fi
rm -f test/widget_test.dart

GRADLE=android/app/build.gradle.kts
# Separate app id: installs next to the existing ShRiAh ERP app without replacing it.
sed -i 's/applicationId = "[^"]*"/applicationId = "com.shriahgroup.erp.flutter"/' "$GRADLE"
sed -i 's/minSdk = flutter.minSdkVersion/minSdk = 23/' "$GRADLE"

MAN=android/app/src/main/AndroidManifest.xml
sed -i 's/android:label="[^"]*"/android:label="ShRiAh ERP (Flutter)"/' "$MAN"
if ! grep -q 'android.permission.INTERNET' "$MAN"; then
  sed -i 's#<application#<uses-permission android:name="android.permission.INTERNET"/>\n    <application#' "$MAN"
fi
# Extra Android permissions requested by later modules live in tools/android_permissions.txt
if [ -f tools/android_permissions.txt ]; then
  while read -r perm; do
    [ -z "$perm" ] && continue
    grep -q "$perm" "$MAN" || sed -i "s#<application#<uses-permission android:name=\"$perm\"/>\n    <application#" "$MAN"
  done < tools/android_permissions.txt
fi

# Some plugins (file_picker) still compile against android-34; androidx needs 36+. Force it for every library module.
ROOT=android/build.gradle.kts
if ! grep -q 'shriah-compile-sdk' "$ROOT"; then
  cat > /tmp/sdkfix.kts <<'KTS'
// shriah-compile-sdk
subprojects {
    plugins.withId("com.android.library") {
        afterEvaluate {
            val a = extensions.getByName("android")
            a.javaClass.getMethod("compileSdkVersion", Int::class.javaPrimitiveType).invoke(a, 36)
        }
    }
}
KTS
  cat /tmp/sdkfix.kts "$ROOT" > /tmp/root.kts && mv /tmp/root.kts "$ROOT"
fi

# App icon from assets/logo.png
for d in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  name=${d%%:*}; size=${d##*:}
  convert assets/logo.png -resize ${size}x${size} "android/app/src/main/res/mipmap-$name/ic_launcher.png" 2>/dev/null || true
done
echo "android prepared"
