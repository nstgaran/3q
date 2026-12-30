#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != "Darwin" ]] || ! xcrun --find xcodebuild >/dev/null 2>&1; then
  echo 'Build cần macOS và Xcode. Ký IPA được thực hiện sau bước biên dịch.' >&2; exit 1
fi
test -f Resources/GameContent/manifest.json || { echo 'Thiếu tài nguyên. Chạy node tools/prepare-ios-content.mjs từ thư mục server.' >&2; exit 1; }
python3 prepare-resources.py
swift test --parallel
xcodebuild -project TamQuocBumChiu.xcodeproj -scheme TamQuocBumChiu -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath build-simulator CODE_SIGNING_ALLOWED=NO build
xcodebuild -project TamQuocBumChiu.xcodeproj -scheme TamQuocBumChiu -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
app="$PWD/build/Build/Products/Release-iphoneos/TamQuocBumChiu.app"
test -x "$app/TamQuocBumChiu"
mkdir -p build/package/Payload
if [[ -e build/package/Payload/TamQuocBumChiu.app ]]; then echo 'Thư mục đóng gói đã tồn tại. Chọn thư mục output mới hoặc chuyển bản cũ đi trước.' >&2; exit 1; fi
ditto "$app" build/package/Payload/TamQuocBumChiu.app
(cd build/package && /usr/bin/zip -qry ../TamQuocBumChiu-iOS-1.1.10-unsigned.ipa Payload)
unzip -tq build/TamQuocBumChiu-iOS-1.1.10-unsigned.ipa
printf '%s\n' "$(xcodebuild -version)" > build/build-toolchain.txt
shasum -a 256 build/TamQuocBumChiu-iOS-1.1.10-unsigned.ipa
echo 'IPA chưa ký: build/TamQuocBumChiu-iOS-1.1.10-unsigned.ipa'
