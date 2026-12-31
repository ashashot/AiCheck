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

swift build -c release --product AiCheck
binary="$(swift build -c release --show-bin-path)/AiCheck"

app=build/AiCheck.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$binary" "$app/Contents/MacOS/AiCheck"
cp Vendor/onnxruntime.xcframework/macos-arm64/libonnxruntime.1.dylib "$app/Contents/Frameworks/"
mkdir -p "$app/Contents/Helpers/llama" "$app/Contents/Resources/Licenses"
cp Vendor/llama/{llama-server,*.dylib} "$app/Contents/Helpers/llama/"
cp Vendor/llama/LICENSE "$app/Contents/Resources/Licenses/llama.cpp.txt"
cp Vendor/onnxruntime.xcframework/LICENSE "$app/Contents/Resources/Licenses/ONNX Runtime.txt"
cp Vendor/onnxruntime.xcframework/ThirdPartyNotices.txt "$app/Contents/Resources/Licenses/ONNX Runtime notices.txt"
cp Resources/Licenses/* "$app/Contents/Resources/Licenses/"
cp LICENSE "$app/Contents/Resources/Licenses/AiCheck.txt"
cp NOTICE "$app/Contents/Resources/Licenses/AiCheck notice.txt"
cp -R Models "$app/Contents/Resources/Models"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD" "$app/Contents/Info.plist"

certificate="${AICHECK_CERTIFICATE:-Apple Development}"
identity="$(security find-identity -v -p codesigning | awk -v kind="$certificate" 'index($0, "\"" kind) {print $2; exit}')"
# The hardened runtime loads only libraries signed by the same team, which an ad-hoc signature can't prove.
options=(--force --sign "${identity:--}")
[[ -n "$identity" ]] && options+=(--options runtime)
# Notarization requires a timestamp from Apple, which needs the network.
[[ -n "$identity" && "$certificate" == "Developer ID"* ]] && options+=(--timestamp)
codesign "${options[@]}" "$app/Contents/Frameworks/"*.dylib "$app/Contents/Helpers/llama/"*
codesign "${options[@]}" "$app"
codesign --verify --deep --strict "$app"
echo "Built $app $VERSION ($BUILD)"
