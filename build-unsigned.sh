#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
log() { printf '[build] %s\n' "$*"; }
if [[ "$(uname -s)" != "Darwin" ]] || ! xcrun --find xcodebuild >/dev/null 2>&1; then
  echo 'Build cần macOS và Xcode. Ký IPA được thực hiện sau bước biên dịch.' >&2; exit 1
fi
test -f Resources/GameContent/manifest.json || { echo 'Thiếu tài nguyên. Chạy node tools/prepare-ios-content.mjs từ thư mục server.' >&2; exit 1; }

JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"
BUILD_SIMULATOR="${BUILD_SIMULATOR:-0}"
BUILD_DEVICE_IPA="${BUILD_DEVICE_IPA:-1}"

log 'Preparing and verifying game resources'
python3 -u prepare-resources.py
python3 check-scene-models.py
python3 check-login-resources.py

if [[ "${SKIP_SWIFT_TESTS:-0}" != "1" ]]; then
  log 'Running Swift protocol tests'
  swift test --parallel
fi

if [[ "$BUILD_SIMULATOR" == "1" ]]; then
  log "Building unsigned iOS Simulator .app for Quick Launch (-jobs $JOBS)"
  xcodebuild \
    -project TamQuocBumChiu.xcodeproj \
    -scheme TamQuocBumChiu \
    -configuration Debug \
    -sdk iphonesimulator \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath build-simulator \
    -jobs "$JOBS" \
    ONLY_ACTIVE_ARCH=NO \
    COMPILER_INDEX_STORE_ENABLE=NO \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=NO \
    build
  sim_app="$PWD/build-simulator/Build/Products/Debug-iphonesimulator/TamQuocBumChiu.app"
  test -x "$sim_app/TamQuocBumChiu"
  log "Simulator .app ready: $sim_app"
fi

if [[ "$BUILD_DEVICE_IPA" == "1" ]]; then
  log "Building unsigned iPhone target (-jobs $JOBS)"
  xcodebuild \
    -project TamQuocBumChiu.xcodeproj \
    -scheme TamQuocBumChiu \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath build \
    -jobs "$JOBS" \
    COMPILER_INDEX_STORE_ENABLE=NO \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    build

  app="$PWD/build/Build/Products/Release-iphoneos/TamQuocBumChiu.app"
  test -x "$app/TamQuocBumChiu"

  log 'Packaging unsigned IPA (fast APFS clone + zip -1)'
  rm -rf build/package build/TamQuocBumChiu-iOS-1.1.10-unsigned.ipa
  mkdir -p build/package/Payload
  if ! cp -cR "$app" build/package/Payload/TamQuocBumChiu.app 2>/dev/null; then
    rm -rf build/package/Payload/TamQuocBumChiu.app
    ditto "$app" build/package/Payload/TamQuocBumChiu.app
  fi
  (cd build/package && /usr/bin/zip -1 -qry ../TamQuocBumChiu-iOS-1.1.10-unsigned.ipa Payload)
  rm -rf build/package

  printf '%s\n' "$(xcodebuild -version)" > build/build-toolchain.txt
  shasum -a 256 build/TamQuocBumChiu-iOS-1.1.10-unsigned.ipa
  log 'IPA chưa ký: build/TamQuocBumChiu-iOS-1.1.10-unsigned.ipa'
fi
