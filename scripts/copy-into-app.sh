#!/bin/bash
# copy-into-app.sh APP IDENTITY: puts the models, llama.cpp and the licenses into the app.
# Used by build-app.sh and by the Xcode project. An empty identity or "-" means an ad-hoc signature.
set -euo pipefail
app="$1" identity="${2:--}"
cd "$(dirname "$0")/.."

[[ -f Models/ru/VERSION && -f Vendor/llama/VERSION ]] || {
  echo "error: Run scripts/fetch-engines.sh and scripts/fetch-models.sh first" >&2; exit 1; }

resources="$app/Contents/Resources" helpers="$app/Contents/Helpers/llama"
rm -rf "$resources/Models" "$resources/Licenses" "$helpers"
mkdir -p "$resources/Licenses" "$helpers"
cp Vendor/llama/{llama-server,*.dylib} "$helpers/"
cp -R Models "$resources/Models"
cp Resources/Licenses/* "$resources/Licenses/"
cp Vendor/llama/LICENSE "$resources/Licenses/llama.cpp.txt"
cp Vendor/onnxruntime.xcframework/LICENSE "$resources/Licenses/ONNX Runtime.txt"
cp Vendor/onnxruntime.xcframework/ThirdPartyNotices.txt "$resources/Licenses/ONNX Runtime notices.txt"
cp LICENSE "$resources/Licenses/AiCheck.txt"
cp NOTICE "$resources/Licenses/AiCheck notice.txt"

# The hardened runtime loads only libraries signed by the same team, which an ad-hoc signature can't prove.
options=(--force --sign "$identity")
[[ "$identity" != "-" ]] && options+=(--options runtime)
# Notarization requires a timestamp from Apple, which needs the network.
[[ -n "${AICHECK_TIMESTAMP:-}" ]] && options+=(--timestamp)
codesign "${options[@]}" "$helpers/"*
