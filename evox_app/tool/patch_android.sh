#!/usr/bin/env bash
# Runs in CI right after `flutter create` (from the evox_app folder).
# Edits the generated Android files: permissions, queries, minimum Android version.
# To add a new phone permission later, add its name to PERMISSIONS below. No workflow edit needed.
set -e

MANIFEST=android/app/src/main/AndroidManifest.xml
PERMISSIONS="INTERNET RECORD_AUDIO READ_CONTACTS CALL_PHONE FOREGROUND_SERVICE FOREGROUND_SERVICE_MICROPHONE POST_NOTIFICATIONS SYSTEM_ALERT_WINDOW REQUEST_IGNORE_BATTERY_OPTIMIZATIONS WAKE_LOCK"

for p in $PERMISSIONS; do
  if ! grep -q "android.permission.$p\"" "$MANIFEST"; then
    sed -i "s#<application#<uses-permission android:name=\"android.permission.$p\"/>\n    <application#" "$MANIFEST"
  fi
done

# The server runs on the same phone over plain http (127.0.0.1).
if ! grep -q 'usesCleartextTraffic' "$MANIFEST"; then
  sed -i 's#<application#<application android:usesCleartextTraffic="true"#' "$MANIFEST"
fi

# Text-to-speech engine must be visible to the app on Android 11+.
if ! grep -q 'TTS_SERVICE' "$MANIFEST"; then
  if grep -q '<queries>' "$MANIFEST"; then
    sed -i 's#<queries>#<queries>\n        <intent><action android:name="android.intent.action.TTS_SERVICE"/></intent>#' "$MANIFEST"
  else
    sed -i 's#<application#<queries>\n        <intent><action android:name="android.intent.action.TTS_SERVICE"/></intent>\n    </queries>\n    <application#' "$MANIFEST"
  fi
fi

# Speech recognizer (wake word "Evox") must be visible to the app on Android 11+.
if ! grep -q 'android.speech.RecognitionService' "$MANIFEST"; then
  sed -i 's#<queries>#<queries>\n        <intent><action android:name="android.speech.RecognitionService"/></intent>#' "$MANIFEST"
fi

# Hands-free mode: the background service that keeps EVOX alive while it listens for "Evox".
if ! grep -q 'flutter_foreground_task.service.ForegroundService' "$MANIFEST"; then
  sed -i 's#</application>#    <service android:name="com.pravera.flutter_foreground_task.service.ForegroundService" android:foregroundServiceType="microphone" android:stopWithTask="true" android:exported="false" />\n    </application>#' "$MANIFEST"
fi

# The microphone library needs Android 6 (API 23) or newer.
if [ -f android/app/build.gradle.kts ]; then
  sed -i 's/minSdk = flutter.minSdkVersion/minSdk = 24/' android/app/build.gradle.kts
fi
if [ -f android/app/build.gradle ]; then
  sed -i -E 's/minSdk(Version)? flutter\.minSdkVersion/minSdk\1 24/' android/app/build.gradle
fi

grep -n 'uses-permission\|TTS_SERVICE\|RecognitionService\|usesCleartextTraffic\|ForegroundService' "$MANIFEST"
grep -n 'minSdk' android/app/build.gradle* || true

# Offline wake-word model (optional; the app falls back if this step fails)
bash "$(dirname "$0")/fetch_kws_model.sh"

# EVOX Operator: Accessibility service (lets EVOX tap/type in Chrome when YOU ask, step by step).
PKG_DIR=android/app/src/main/kotlin/dev/evox/evox_app
mkdir -p "$PKG_DIR" android/app/src/main/res/xml android/app/src/main/res/values
cp tool/android/EvoxAccessibilityService.kt "$PKG_DIR/EvoxAccessibilityService.kt"
cp tool/android/MainActivity.kt "$PKG_DIR/MainActivity.kt"
cp tool/android/PinVault.kt "$PKG_DIR/PinVault.kt"
cp tool/android/evox_accessibility.xml android/app/src/main/res/xml/evox_accessibility.xml
cat > android/app/src/main/res/values/evox_strings.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="evox_accessibility_description">EVOX Operator: আপনি বললে স্ক্রিন পড়ে ট্যাপ ও টাইপ করে কাজ করে। পাসওয়ার্ড পড়ে না।</string>
</resources>
XML
if ! grep -q 'EvoxAccessibilityService' "$MANIFEST"; then
  sed -i 's#</application>#    <service android:name=".EvoxAccessibilityService" android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE" android:exported="true" android:label="EVOX Operator">\n            <intent-filter><action android:name="android.accessibilityservice.AccessibilityService"/></intent-filter>\n            <meta-data android:name="android.accessibilityservice" android:resource="@xml/evox_accessibility"/>\n        </service>\n    </application>#' "$MANIFEST"
fi
grep -n 'EvoxAccessibilityService' "$MANIFEST"
ls "$PKG_DIR"
