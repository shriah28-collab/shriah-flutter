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

# Business data and the login never go into the phone's cloud backup or to another phone.
if ! grep -q 'android:allowBackup' "$MAN"; then
  sed -i 's#<application#<application android:allowBackup="false" android:fullBackupContent="false" android:dataExtractionRules="@xml/no_backup"#' "$MAN"
fi
mkdir -p android/app/src/main/res/xml
cat > android/app/src/main/res/xml/no_backup.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<data-extraction-rules><cloud-backup><exclude domain="root"/><exclude domain="file"/><exclude domain="database"/><exclude domain="sharedpref"/><exclude domain="external"/></cloud-backup><device-transfer><exclude domain="root"/><exclude domain="file"/><exclude domain="database"/><exclude domain="sharedpref"/><exclude domain="external"/></device-transfer></data-extraction-rules>
XML

# Google Maps key (GitHub secret MAPS_API_KEY). Never committed: written only into the CI-generated manifest.
if [ -n "${MAPS_API_KEY:-}" ] && ! grep -q 'com.google.android.geo.API_KEY' "$MAN"; then
  sed -i "s#</application>#    <meta-data android:name=\"com.google.android.geo.API_KEY\" android:value=\"${MAPS_API_KEY}\"/>\n    </application>#" "$MAN"
  echo "google maps key added"
fi

# WhatsApp invoice share (native, same as the web app's WaShare plugin): MainActivity with a method channel + FileProvider.
KT=android/app/src/main/kotlin/com/shriahgroup/shriah_erp
mkdir -p "$KT" android/app/src/main/res/xml
cp tools/android_src/MainActivity.kt "$KT/MainActivity.kt"
cp tools/android_src/wa_share_paths.xml android/app/src/main/res/xml/wa_share_paths.xml
if ! grep -q 'washare' "$MAN"; then
  sed -i 's#</application>#    <provider android:name="androidx.core.content.FileProvider" android:authorities="${applicationId}.washare" android:exported="false" android:grantUriPermissions="true">\n            <meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/wa_share_paths"/>\n        </provider>\n    </application>#' "$MAN"
fi
# ML Kit document scanner (Import from Invoice): same scanner as the web app's Android build.
if ! grep -q 'play-services-mlkit-document-scanner' "$GRADLE"; then
  printf '\ndependencies {\n    implementation("com.google.android.gms:play-services-mlkit-document-scanner:16.0.0-beta1")\n}\n' >> "$GRADLE"
fi
if ! grep -q 'androidx.core:core' "$GRADLE"; then
  printf '\ndependencies {\n    implementation("androidx.core:core-ktx:1.13.1")\n}\n' >> "$GRADLE"
fi
# Android 11+: let the app open WhatsApp directly.
if ! grep -q 'com.whatsapp' "$MAN"; then
  sed -i 's#<application#<queries><package android:name="com.whatsapp"/><package android:name="com.whatsapp.w4b"/><intent><action android:name="android.speech.RecognitionService"/></intent></queries>\n    <application#' "$MAN"
fi

# Some plugins (file_picker) still compile against android-34; androidx needs 36+.
# Raise every library module's compileSdk while AGP finalizes its DSL (Groovy keeps it untyped).
ROOT=android/build.gradle.kts
cat > android/sdkfix.gradle <<'GRADLE'
subprojects {
    plugins.withId('com.android.library') {
        def comps = project.extensions.findByName('androidComponents')
        if (comps != null) {
            comps.finalizeDsl { ext -> if ((ext.compileSdk ?: 0) < 36) ext.compileSdk = 36 }
        }
    }
}
// Release lint crashes on this JDK (lint bug) and adds nothing to a CI build.
allprojects {
    tasks.matching { it.name.startsWith('lintVital') }.configureEach { enabled = false }
}
GRADLE
if ! grep -q 'sdkfix.gradle' "$ROOT"; then
  { echo 'apply(from = "sdkfix.gradle")'; cat "$ROOT"; } > /tmp/root.kts && mv /tmp/root.kts "$ROOT"
fi

# App icon: made from assets/logo.png and kept in the repo (the build machine has no image tools).
cp -r tools/android_src/icons/. android/app/src/main/res/
echo "android prepared"
