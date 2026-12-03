#!/bin/sh
# run-golden.sh — ESC/P2 golden-checksum regression for the TirageRIP core.
#
# usage: run-golden.sh <build-dir> <xml-dir> [--update]
#
# Every case in cases.txt renders a fixed test pattern through `testpattern`
# and hashes the ESC/P2 stream. The hashes were first generated from the
# unmodified Gutenprint 5.3.5 engine (commit "import: vendor gutenprint-5.3.5
# subset verbatim" + static registry, which does not affect output). A later
# commit may only change a hash when the commit message says why.
#
# cases.txt columns:  name  driver  channels  resolution
#   channels  = N   -> raw N-channel 16-bit mode (InputImageType=Raw,
#                      ColorCorrection=Raw), one isolated ramp per channel
#   channels  = rgb -> the stock RGB 8-bit sample pattern (color pipeline)
#   resolution = -  -> driver default
set -eu
BUILD=$1; XML=$2; MODE=${3:-check}
HERE=$(cd "$(dirname "$0")" && pwd)
TP="$BUILD/testpattern"
TMP=${TMPDIR:-/tmp}/tirage-golden.$$
mkdir -p "$TMP"; trap 'rm -rf "$TMP"' EXIT
export STP_DATA_PATH="$XML"
unset STP_DEBUG
fail=0; out="$TMP/sums.txt"; : > "$out"

gen_raw() { # driver channels resolution
  printf 'printer %s;\nmode extended %s 16;\n' "$1" "$2"
  [ "$3" != "-" ] && printf 'parameter Resolution %s;\n' "$3"
  printf 'parameter PageSize Letter;\nparameter DitherAlgorithm Adaptive;\nparameter ColorCorrection Raw;\n'
  printf 'hsize 0.2;\nvsize 0.2;\nleft 0.0;\ntop 0.0;\ngamma 1.0;\nink_limit 1.0;\ndensity 1.0;\nblackline 0;\nsteps 16;\n'
  ch=0
  while [ $ch -lt "$2" ]; do
    line="xpattern"; k=0
    while [ $k -lt "$2" ]; do
      if [ $k -eq $ch ]; then line="$line 0.0 1.0 1.0"; else line="$line 0.0 0.0 1.0"; fi
      k=$((k+1))
    done
    printf '%s;\n' "$line"; ch=$((ch+1))
  done
}
gen_rgb() { # driver resolution
  sed -e "s/^printer .*/printer $1;/" \
      -e "s/^parameter Resolution .*/$( [ "$2" != "-" ] && printf 'parameter Resolution %s;' "$2" )/" \
      -e 's/^parameter MediaType .*//' -e 's/^hsize .*/hsize 0.2;/' -e 's/^vsize .*/vsize 0.2;/' \
      "$HERE/../../src/testpattern/testpattern.sample"
}

grep -vE '^\s*(#|$)' "$HERE/cases.txt" | while read -r name driver channels res; do
  if [ "$channels" = "rgb" ]; then gen_rgb "$driver" "$res" > "$TMP/$name.tp"
  else gen_raw "$driver" "$channels" "$res" > "$TMP/$name.tp"; fi
  if "$TP" < "$TMP/$name.tp" > "$TMP/$name.prn" 2> "$TMP/$name.err"; then
    sum=$(shasum -a 256 < "$TMP/$name.prn" | cut -d' ' -f1)
    size=$(wc -c < "$TMP/$name.prn" | tr -d ' ')
    printf '%s %s %s\n' "$name" "$sum" "$size" >> "$out"
  else
    printf '%s RUN-FAILED 0\n' "$name" >> "$out"
    echo "FAIL(run): $name — $(tail -1 "$TMP/$name.err")" >&2
  fi
done

if [ "$MODE" = "--update" ]; then
  cp "$out" "$HERE/sums.txt"; echo "updated $(wc -l < "$out" | tr -d ' ') golden sums"; exit 0
fi
if ! diff -u "$HERE/sums.txt" "$out"; then echo "GOLDEN MISMATCH" >&2; exit 1; fi
grep -q RUN-FAILED "$out" && { echo "GOLDEN: some cases failed to run" >&2; exit 1; }
echo "golden: $(wc -l < "$out" | tr -d ' ') cases match"
