#!/bin/bash
# Makes build/AiCheck-VERSION.zip, which opens on any Mac without warnings: signed with Developer ID
# and notarized by Apple. Publishes nothing. Needs, once:
#   - the certificate "Developer ID Application" (Xcode → Settings → Accounts → Manage Certificates);
#   - xcrun notarytool store-credentials AiCheck
set -euo pipefail
cd "$(dirname "$0")/.."
source version.env

security find-identity -v -p codesigning | grep -q '"Developer ID Application' || {
  echo 'No "Developer ID Application" certificate in the keychain. See the top of this script.' >&2; exit 1; }
xcrun notarytool history --keychain-profile AiCheck >/dev/null || {
  echo 'No saved notarization account. Run: xcrun notarytool store-credentials AiCheck' >&2; exit 1; }

AICHECK_CERTIFICATE="Developer ID Application" scripts/build-app.sh
app=build/AiCheck.app
zip="build/AiCheck-$VERSION.zip"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
xcrun notarytool submit "$zip" --keychain-profile AiCheck --wait
xcrun stapler staple "$app"
# Again, now with Apple's ticket inside, so the app also opens offline.
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
spctl --assess --type execute --verbose "$app"
shasum -a 256 "$zip"
