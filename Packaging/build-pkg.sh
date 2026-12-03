#!/bin/sh
# Build a universal Release bundle, stage it, sign, make a .pkg, notarize and staple.
#
#   Packaging/build-pkg.sh [--team TEAMID] [--notarize PROFILE]
#                          [--sign "Developer ID Application: ..."] [--installer-sign "Developer ID Installer: ..."]
#
# Signing identities come, in order of precedence, from the options, from
# Packaging/signing.env (TEAM_ID=..., NOTARY_PROFILE=...; not committed) and
# from the keychain: with a team id the script finds that team's
# "Developer ID Application" and "Developer ID Installer" certificates itself.
# Notarization uses a notarytool keychain profile created once with
#   xcrun notarytool store-credentials PROFILE --apple-id ... --team-id ... --password <app-specific>
# Packaging is a Terminal step on purpose: Xcode's signing panel and the
# Organizer's notarize button only cover app targets, not a CUPS filter .pkg.
set -eu
# Keep the Homebrew / CMake.app tools this script relies on (cmake, ninja)
# reachable even from a minimal environment (a double-clicked .command, launchd).
PATH="/opt/homebrew/bin:/usr/local/bin:/Applications/CMake.app/Contents/bin:$PATH"
export PATH
HERE=$(cd "$(dirname "$0")/.." && pwd)
SIGN=""; ISIGN=""; TEAM_ID=""; NOTARY_PROFILE=""
[ -f "$HERE/Packaging/signing.env" ] && . "$HERE/Packaging/signing.env"
while [ $# -gt 0 ]; do
  case "$1" in
    --sign) SIGN=$2; shift 2;;
    --installer-sign) ISIGN=$2; shift 2;;
    --team) TEAM_ID=$2; shift 2;;
    --notarize) NOTARY_PROFILE=$2; shift 2;;
    *) echo "unknown option $1" >&2; exit 2;;
  esac
done
find_identity() {   # $1 = "Developer ID Application" | "Developer ID Installer"
  security find-identity -v -p "$2" 2>/dev/null | grep "$1" | grep "($TEAM_ID)" | head -1 | sed -E 's/^ *[0-9]+\) [0-9A-F]+ "(.*)"$/\1/'
}
if [ -n "$TEAM_ID" ]; then
  [ -z "$SIGN" ] && SIGN=$(find_identity "Developer ID Application" codesigning || true)
  [ -z "$ISIGN" ] && ISIGN=$(find_identity "Developer ID Installer" basic || true)
  [ -z "$SIGN" ] && echo "build-pkg: no Developer ID Application certificate for team $TEAM_ID in the keychain" >&2
  [ -z "$ISIGN" ] && echo "build-pkg: no Developer ID Installer certificate for team $TEAM_ID; create one in Xcode > Settings > Accounts > Manage Certificates (the package will be unsigned and cannot be notarized)" >&2
fi
echo "build-pkg: application identity: ${SIGN:-none}; installer identity: ${ISIGN:-none}; notarize: ${NOTARY_PROFILE:-no}"
BUILD="$HERE/build/release"
STAGE="$HERE/Packaging/out/root/Library/Printers/TirageRIP"
OUT="$HERE/Packaging/out"
VERSION=$(sed -n 's/^  VERSION \([0-9.]*\).*/\1/p' "$HERE/Core/CMakeLists.txt" | head -1)
rm -rf "$OUT"; mkdir -p "$STAGE"
cmake -S "$HERE/Core" -B "$BUILD" -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_OSX_ARCHITECTURES="arm64;x86_64" -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 >/dev/null
cmake --build "$BUILD"
ctest --test-dir "$BUILD" --output-on-failure
cmake --install "$BUILD" --prefix "$STAGE" >/dev/null
mkdir -p "$OUT/root/Library/LaunchDaemons"
cp "$HERE/Packaging/launchd/com.richardboutwell.tiragerip.profiles.plist" "$OUT/root/Library/LaunchDaemons/"
if [ -n "$SIGN" ]; then
  # Sign inside-out: every helper tool first, then the bundle. The bundle's
  # main executable (CFBundleExecutable) must be left to the bundle pass;
  # signing it by path makes codesign sign the whole bundle early and reject
  # the helpers that are still unsigned ("code object is not signed at all").
  MAIN=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$STAGE/TirageRIP.bundle/Contents/Info.plist")
  for f in "$STAGE"/TirageRIP.bundle/Contents/MacOS/*; do
    [ "$(basename "$f")" = "$MAIN" ] && continue
    codesign --force --options runtime --timestamp --sign "$SIGN" "$f"
  done
  codesign --force --options runtime --timestamp --sign "$SIGN" "$STAGE/TirageRIP.bundle"
  # The print dialog extension is its own bundle, loaded into the print
  # system's dialog host; signed like the tools.
  if [ -d "$STAGE/plugin/TirageRIPPDE.plugin" ]; then
    codesign --force --options runtime --timestamp --sign "$SIGN" "$STAGE/plugin/TirageRIPPDE.plugin"
  fi
fi
PKGARGS="--root $OUT/root --identifier com.richardboutwell.tiragerip --version $VERSION --scripts $HERE/Packaging/scripts --install-location /"
if [ -n "$ISIGN" ]; then
  pkgbuild $PKGARGS --sign "$ISIGN" "$OUT/TirageRIP-$VERSION.pkg"
else
  pkgbuild $PKGARGS "$OUT/TirageRIP-$VERSION.pkg"
fi
echo "built $OUT/TirageRIP-$VERSION.pkg"
if [ -n "$NOTARY_PROFILE" ]; then
  if [ -z "$ISIGN" ] || [ -z "$SIGN" ]; then
    echo "build-pkg: not notarizing: both Developer ID identities are required" >&2
    exit 3
  fi
  echo "build-pkg: submitting to Apple's notary service (profile $NOTARY_PROFILE) ..."
  xcrun notarytool submit "$OUT/TirageRIP-$VERSION.pkg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$OUT/TirageRIP-$VERSION.pkg"
  spctl --assess --type install "$OUT/TirageRIP-$VERSION.pkg" && echo "build-pkg: notarized and stapled; Gatekeeper accepts it"
fi
