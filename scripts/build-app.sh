#!/bin/bash
# Builds build/AiCheck.app, signed with the first Apple Development certificate if there is one,
# or with the kind of certificate named in AICHECK_CERTIFICATE (see release.sh).
# A stable signature matters: macOS ties the Accessibility permission to it, and with an ad-hoc
# signature the permission is lost on every build.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
source version.env
scripts/fetch-engines.sh
scripts/fetch-models.sh

swift build -c release --product AiCheckBinary
binary="$(swift build -c release --show-bin-path)/AiCheckBinary"

app=build/AiCheck.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$binary" "$app/Contents/MacOS/AiCheck"
cp Vendor/onnxruntime.xcframework/macos-arm64/libonnxruntime.1.dylib "$app/Contents/Frameworks/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD" "$app/Contents/Info.plist"

certificate="${AICHECK_CERTIFICATE:-Apple Development}"
identity="$(security find-identity -v -p codesigning | awk -v kind="$certificate" 'index($0, "\"" kind) {print $2; exit}')"
options=(--force --sign "${identity:--}")
[[ -n "$identity" ]] && options+=(--options runtime)
if [[ -n "$identity" && "$certificate" == "Developer ID"* ]]; then
  options+=(--timestamp)
  export AICHECK_TIMESTAMP=1
fi
scripts/copy-into-app.sh "$app" "$identity"
codesign "${options[@]}" "$app/Contents/Frameworks/"*.dylib
codesign "${options[@]}" "$app"
codesign --verify --deep --strict "$app"
echo "Built $app $VERSION ($BUILD)"
