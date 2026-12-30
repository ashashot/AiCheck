#!/bin/bash
# Downloads the inference engine into Vendor/ and wraps it as an XCFramework for SwiftPM.
# `xcodebuild -create-xcframework` needs the full Xcode, so the wrapper is written by hand.
set -euo pipefail
cd "$(dirname "$0")/.."

# From 1.29 on, the official macOS builds report usage to Microsoft by default (see Privacy.md in
# their repository). 1.28.x has no network code at all. Don't move to a build that has it.
version=1.28.3
sha256=c436bd9f47dbce6f6311ccc21de97f829b3c862c09d24aa321958cb72f0a1d32
framework=Vendor/onnxruntime.xcframework
[[ "$(cat "$framework/VERSION" 2>/dev/null)" == "$version" ]] && exit 0

temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
curl -fsSL -o "$temp/ort.tgz" \
  "https://github.com/microsoft/onnxruntime/releases/download/v$version/onnxruntime-osx-arm64-$version.tgz"
echo "$sha256  $temp/ort.tgz" | shasum -a 256 -c - >/dev/null
tar xzf "$temp/ort.tgz" -C "$temp" --strip-components 1

if nm -u "$temp/lib/libonnxruntime.$version.dylib" | grep -qE 'NSURLSession|_nw_|_getaddrinfo|_connect$'; then
  echo "ONNX Runtime $version can use the network; refusing it." >&2
  exit 1
fi

rm -rf "$framework"
mkdir -p "$framework/macos-arm64/Headers"
cp "$temp/lib/libonnxruntime.$version.dylib" "$framework/macos-arm64/libonnxruntime.1.dylib"
cp "$temp/include/"onnxruntime_{c_api,ep_c_api,error_code}.h "$framework/macos-arm64/Headers/"
cp "$temp/LICENSE" "$temp/ThirdPartyNotices.txt" "$framework/"
cat > "$framework/macos-arm64/Headers/module.modulemap" <<'MAP'
module COnnxRuntime {
    header "onnxruntime_c_api.h"
    export *
}
MAP
cat > "$framework/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>AvailableLibraries</key>
	<array>
		<dict>
			<key>HeadersPath</key><string>Headers</string>
			<key>LibraryIdentifier</key><string>macos-arm64</string>
			<key>LibraryPath</key><string>libonnxruntime.1.dylib</string>
			<key>SupportedArchitectures</key><array><string>arm64</string></array>
			<key>SupportedPlatform</key><string>macos</string>
		</dict>
	</array>
	<key>CFBundlePackageType</key><string>XFWK</string>
	<key>XCFrameworkFormatVersion</key><string>1.0</string>
</dict>
</plist>
PLIST
echo "$version" > "$framework/VERSION"
echo "Fetched ONNX Runtime $version"
