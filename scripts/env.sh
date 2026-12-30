# Sourced by the other scripts.
# SwiftUI's @State is a macro in SDK 27, and its plugin ships only with the full Xcode.
# With just the Command Line Tools, build against the newest SDK 26 instead.
if [[ -z "${SDKROOT:-}" && "$(xcode-select -p)" == */CommandLineTools ]]; then
  sdk="$(ls -d "$(xcode-select -p)"/SDKs/MacOSX26.*.sdk 2>/dev/null | sort -V | tail -1 || true)"
  [[ -n "$sdk" ]] && export SDKROOT="$sdk"
fi
