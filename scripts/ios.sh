#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
MODE="${1:-all}"
case "$MODE" in
  all|device|simulator) ;;
  *) echo "Usage: $0 [all|device|simulator]" >&2; exit 2 ;;
esac
mkdir -p artifacts
ROOT="$(pwd)"
BUILD="$(mktemp -d)"
xcodegen generate --spec ios/project.yml
args=(-project ios/Wheel.xcodeproj -scheme Wheel -derivedDataPath "$BUILD/derived")
if [[ "$MODE" != simulator ]]; then
  xcodebuild "${args[@]}" -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" build
  APP="$BUILD/derived/Build/Products/Release-iphoneos/Wheel.app"
  plutil -lint "$APP/Info.plist"
  test ! -e "$APP/embedded.mobileprovision"
  test ! -e "$APP/_CodeSignature"
  test -f "$APP/Assets.car"
  xcrun lipo "$APP/Wheel" -verify_arch arm64
  xcrun vtool -show-build "$APP/Wheel" | grep -Ei 'platform[[:space:]]+IOS[[:space:]]*$'
  mkdir "$BUILD/Payload"
  ditto "$APP" "$BUILD/Payload/Wheel.app"
  (cd "$BUILD" && zip -qry Wheel-unsigned.ipa Payload)
  cp "$BUILD/Wheel-unsigned.ipa" "$ROOT/artifacts/"
  unzip -tq "$ROOT/artifacts/Wheel-unsigned.ipa"
  (cd "$ROOT/artifacts" && shasum -a 256 Wheel-unsigned.ipa | tee Wheel-unsigned.sha256)
fi
if [[ "$MODE" == device ]]; then exit 0; fi

# Device binaries above remain unsigned. Only the simulator's test runner uses ad-hoc signing.
DEVICE="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
phones = [(runtime, d) for runtime, entries in devices.items() if ".iOS-26-" in runtime
          for d in entries if d["name"].startswith("iPhone")]
if not phones:
    sys.exit("No iPhone with an iOS 26 runtime on this host")
print(max(phones, key=lambda x:(x[0], "Pro" in x[1]["name"], x[1]["name"]))[1]["udid"])
')"
echo "UI tests on iPhone Simulator $DEVICE"
# Let the freshly provisioned simulator finish its first boot before XCTest
# starts the application launch clock. This also works with an already booted phone.
xcrun simctl bootstatus "$DEVICE" -b
run_ui_tests() {
  xcodebuild "${args[@]}" -configuration Debug -destination "platform=iOS Simulator,id=$DEVICE" \
    -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
    CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- test
}

# A cold runner can time out loading accessibility before XCTest starts.
# Retry that startup failure once on the warm device. Never retry a test case.
if run_ui_tests 2>&1 | tee "$BUILD/ui.log"; then
  exit 0
else
  status=$?
fi
if grep -Fq 'Timed out waiting for AX loaded notification' "$BUILD/ui.log" &&
   ! grep -Eq 'Test Case |Test case .+ (passed|failed)' "$BUILD/ui.log"; then
  echo "Simulator accessibility timed out before testing. Retrying initialization once."
  xcrun simctl bootstatus "$DEVICE" -b
  run_ui_tests
else
  exit "$status"
fi
