#!/bin/sh
# Generate a PPD for every curated driver and run cupstestppd on it (skipped
# where cupstestppd is not installed). Usage: ppd-lint.sh GENPPD PRINTERS.TXT
GENPPD=$1; LIST=$2; TMP=${TMPDIR:-/tmp}/tirage-ppd-lint.$$; fail=0; n=0
command -v cupstestppd >/dev/null 2>&1 || { echo "ppd-lint: cupstestppd not installed, skipped"; exit 0; }
mkdir -p "$TMP"
for d in $(grep -v '^#' "$LIST" | awk 'NF {print $1}'); do
  n=$((n+1))
  if ! "$GENPPD" --driver "$d" --output "$TMP/$d.ppd" 2>"$TMP/$d.err"; then
    echo "ppd-lint: $d: tirage-genppd failed: $(head -1 "$TMP/$d.err")"; fail=1; continue
  fi
  if ! cupstestppd -q "$TMP/$d.ppd"; then
    echo "ppd-lint: $d:"; cupstestppd "$TMP/$d.ppd" | grep -E 'FAIL' | head -3; fail=1
  fi
done
rm -rf "$TMP"
[ $fail = 0 ] && echo "ppd-lint: $n PPDs pass cupstestppd"
exit $fail
