#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p artifacts
ROOT="$(pwd)"
BUILD="$(mktemp -d)"
xcodegen generate --spec ios/project.yml
args=(-project ios/Wheel.xcodeproj -scheme Wheel -derivedDataPath "$BUILD/derived" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO)
xcodebuild "${args[@]}" -configuration Debug -destination 'generic/platform=iOS Simulator' build
xcodebuild "${args[@]}" -configuration Release -destination 'generic/platform=iOS' CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" build
APP="$BUILD/derived/Build/Products/Release-iphoneos/Wheel.app"
plutil -lint "$APP/Info.plist"
test ! -e "$APP/embedded.mobileprovision"
xcrun lipo -verify_arch arm64 "$APP/Wheel"
xcrun vtool -show-build "$APP/Wheel" | grep -Ei 'platform[[:space:]]+IOS[[:space:]]*$'
mkdir "$BUILD/Payload"
ditto "$APP" "$BUILD/Payload/Wheel.app"
cd "$BUILD"
zip -qry "$ROOT/artifacts/Wheel-unsigned.ipa" Payload
unzip -tq "$ROOT/artifacts/Wheel-unsigned.ipa"
