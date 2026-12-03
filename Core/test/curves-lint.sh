#!/bin/sh
# tirage-curves lint and dump with --driver check a file as the filter does on
# a queue with that driver: a .tiragecurves made for another printer is
# refused, as a .tcp is. Without --driver a .tiragecurves is checked against
# the printer it names. Usage: curves-lint.sh TIRAGE-CURVES FIXTURES
TOOL=$1; FX=$2; TMP=${TMPDIR:-/tmp}/tirage-curves-lint.$$; fail=0
mkdir -p "$TMP"; trap 'rm -rf "$TMP"' EXIT

# expect EXIT TEXT ARGS...: the tool exits with EXIT and its output contains TEXT
expect() {
  want=$1; text=$2; shift 2
  out=$("$TOOL" "$@" 2>&1); got=$?
  if [ "$got" != "$want" ] || ! printf '%s\n' "$out" | grep -qF "$text"; then
    echo "curves-lint: tirage-curves $*: exit $got, wanted $want and \"$text\":"; echo "$out" | head -3; fail=1
  fi
}

X="$TMP/Other9880.tiragecurves"
"$TOOL" import-quad "$FX/Fixture Old.quad" --driver escp2-9880 --name Other9880 -o "$X" >/dev/null ||
  { echo "curves-lint: import-quad failed"; exit 1; }
expect 1 "made for escp2-9880, this queue is escp2-p800" lint "$X" --driver escp2-p800
expect 1 "made for escp2-9880, this queue is escp2-p800" dump "$X" --driver escp2-p800
expect 0 "OK (Other9880, escp2-9880, 8 channels, 1 input)" lint "$X" --driver escp2-9880
expect 0 "driver: escp2-9880" dump "$X" --driver escp2-9880
expect 0 "OK (Other9880, escp2-9880, 8 channels, 1 input)" lint "$X"
# a .tcp made for another printer keeps its loader's message
expect 1 "made for escp2-p800, this queue is escp2-9880" lint "$FX/v2-gray.tcp" --driver escp2-9880
[ $fail = 0 ] && echo "curves-lint: 6 checks pass"
exit $fail
