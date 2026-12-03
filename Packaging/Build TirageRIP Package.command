#!/bin/sh
# Double-click to build, sign, notarize and staple the TirageRIP installer.
# It runs Packaging/build-pkg.sh (same folder as this file, or the repo's
# usual place if this file was copied elsewhere) and keeps the window open
# so the result can be read. Output: Packaging/out/TirageRIP-<version>.pkg
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT="$HERE/build-pkg.sh"
if [ ! -f "$SCRIPT" ]; then
  echo "build-pkg.sh not found next to this file or in the TirageRIP repo."
  printf 'Press Return to close. '; read -r _; exit 1
fi
echo "TirageRIP: building, signing and notarizing the installer ..."
echo
sh "$SCRIPT"; status=$?
echo
if [ "$status" -eq 0 ]; then
  echo "Done. The installer is in $(dirname "$SCRIPT")/out"
  open "$(dirname "$SCRIPT")/out"
else
  echo "Packaging failed (exit $status). Scroll up for the reason."
fi
printf 'Press Return to close this window. '; read -r _
