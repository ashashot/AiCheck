#!/bin/bash
# Builds build/AiCheck.app, signed with the first Apple Development certificate if there is one.
# A stable signature matters: macOS ties the Accessibility permission to it, and with an ad-hoc
# signature the permission is lost on every build.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
source version.env

swift build -c release --product AiCheck
binary="$(swift build -c release --show-bin-path)/AiCheck"

app=build/AiCheck.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/AiCheck"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD" "$app/Contents/Info.plist"

identity="$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')"
codesign --force --options runtime --sign "${identity:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app $VERSION ($BUILD)"
