#!/usr/bin/env bash
# Build MeetNote mobile release artifacts (Android APK/AAB, iOS IPA).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/apps/meetnote_app"
OUT="$ROOT/dist/mobile"
PLATFORM="${1:-all}" # android | ios | all

mkdir -p "$OUT"
cd "$APP"

echo "==> flutter pub get"
flutter pub get

build_android() {
  if ! flutter doctor -v 2>/dev/null | grep -q "Android toolchain.*✓"; then
    # flutter doctor marks Android with ✗ when SDK missing
    if ! command -v sdkmanager >/dev/null 2>&1 && [[ -z "${ANDROID_HOME:-}${ANDROID_SDK_ROOT:-}" ]]; then
      echo "Android SDK not found. Install Android Studio / SDK, then re-run:"
      echo "  ./scripts/build_mobile_release.sh android"
      return 1
    fi
  fi
  echo "==> Android APK (release)"
  flutter build apk --release
  cp -f build/app/outputs/flutter-apk/app-release.apk "$OUT/meetnote-${MEETNOTE_VERSION:-1.0.0}-release.apk"
  echo "==> Android App Bundle (Play Store)"
  flutter build appbundle --release
  cp -f build/app/outputs/bundle/release/app-release.aab "$OUT/meetnote-${MEETNOTE_VERSION:-1.0.0}-release.aab"
  ls -lh "$OUT"/*.{apk,aab} 2>/dev/null || true
  echo "Note: current gradle uses debug signing for release (sideload OK; replace for Play Store)."
}

build_ios() {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "iOS builds require macOS + Xcode."
    return 1
  fi
  local identities
  identities="$(security find-identity -v -p codesigning 2>/dev/null | grep -c 'iPhone\|Apple Development\|Apple Distribution' || true)"
  if [[ "${identities}" -lt 1 ]]; then
    echo "No Apple code-signing identity found."
    echo "Open Xcode → Settings → Accounts, add Apple ID / Team, then either:"
    echo "  1) flutter build ipa --release"
    echo "  2) open ios/Runner.xcworkspace and Archive"
    echo "Building unsigned iOS release (.app) for CI artifact only..."
    flutter build ios --release --no-codesign
    local app_path="build/ios/iphoneos/Runner.app"
    if [[ -d "$app_path" ]]; then
      ditto -c -k --sequesterRsrc --keepParent "$app_path" \
        "$OUT/meetnote-${MEETNOTE_VERSION:-1.0.0}-ios-unsigned.app.zip"
      ls -lh "$OUT"/*ios-unsigned* 2>/dev/null || true
      echo "Unsigned .app is NOT installable on a device without signing."
    fi
    return 0
  fi
  echo "==> iOS IPA (release)"
  flutter build ipa --release
  local ipa
  ipa="$(ls -1 build/ios/ipa/*.ipa 2>/dev/null | head -1 || true)"
  if [[ -n "$ipa" ]]; then
    cp -f "$ipa" "$OUT/$(basename "$ipa")"
    ls -lh "$OUT"/*.ipa
  else
    echo "IPA not found under build/ios/ipa — check Xcode signing / export options."
    return 1
  fi
}

case "$PLATFORM" in
  android) build_android ;;
  ios) build_ios ;;
  all)
    android_ok=0
    ios_ok=0
    build_android && android_ok=1 || true
    build_ios && ios_ok=1 || true
    if [[ "$android_ok" -eq 0 && "$ios_ok" -eq 0 ]]; then
      echo "No mobile packages produced. See messages above."
      exit 1
    fi
    ;;
  *)
    echo "Usage: $0 [android|ios|all]"
    exit 2
    ;;
esac

echo
echo "Artifacts: $OUT"
