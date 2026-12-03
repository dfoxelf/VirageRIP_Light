#!/bin/sh
# The Paper Size menu and custom sizes. Every curated driver's PPD lists only
# the standard sheets (tirage-ppd.c paper_sizes) that fit the printer, the
# four size tables agree, and custom sizes are declared. Then rastertotirage
# is run on a 24 x 18 in raster: a custom size, and a size name the PPD does
# not list (a stale preset), must both reach the printer as 24 x 18 in, and
# Letter as 8.5 x 11 in.
# Usage: ppd-sizes.sh GENPPD RASTERTOTIRAGE MKRASTER PRINTERS.TXT
GENPPD=$1; FILTER=$2; MKRASTER=$3; LIST=$4
TMP=${TMPDIR:-/tmp}/tirage-ppd-sizes.$$; fail=0; n=0
mkdir -p "$TMP"; trap 'rm -rf "$TMP"' EXIT
ALLOWED=" c8x10 A4 Letter Legal Tabloid A3 SuperB A2 EngineeringC A1 "
names() { grep "^\*$1 " "$2" | sed 's/^\*[A-Za-z]* \([^/:]*\).*/\1/' | tr '\n' ' '; }

for d in $(grep -v '^#' "$LIST" | awk 'NF {print $1}'); do
  n=$((n+1)); ppd="$TMP/$d.ppd"
  if ! "$GENPPD" --driver "$d" --output "$ppd" 2>"$TMP/$d.err"; then
    echo "ppd-sizes: $d: tirage-genppd failed: $(head -1 "$TMP/$d.err")"; fail=1; continue
  fi
  sizes=$(names PageSize "$ppd")
  for k in PageRegion ImageableArea PaperDimension; do
    [ "$(names $k "$ppd")" = "$sizes" ] || { echo "ppd-sizes: $d: *$k list differs from *PageSize"; fail=1; }
  done
  maxw=$(sed -n 's/^\*MaxMediaWidth: *"\([0-9.]*\)".*/\1/p' "$ppd")
  [ -n "$maxw" ] && grep -q '^\*CustomPageSize True:' "$ppd" || { echo "ppd-sizes: $d: no custom page size"; fail=1; }
  for s in $sizes; do
    case "$ALLOWED" in *" $s "*) ;; *) echo "ppd-sizes: $d: unexpected size $s"; fail=1 ;; esac
    w=$(sed -n "s/^\*PaperDimension $s\/[^:]*:[[:space:]]*\"\([0-9.]*\) .*/\1/p" "$ppd")
    awk -v w="$w" -v m="$maxw" 'BEGIN { exit !(w > 0 && w <= m) }' ||
      { echo "ppd-sizes: $d: $s is $w pt wide, the printer takes $maxw"; fail=1; }
  done
  dflt=$(sed -n 's/^\*DefaultPageSize: *//p' "$ppd")
  case " $sizes" in *" $dflt "*) ;; *) echo "ppd-sizes: $d: default $dflt is not listed"; fail=1 ;; esac
  # What each paper width gets: 13 in, 17 in, 24 in and up.
  case $d in
    escp2-p600|escp2-p800|escp2-7880|escp2-9880)
      case $d in
	escp2-p600) want="c8x10 A4 Letter Legal Tabloid A3 SuperB " ;;
	escp2-p800) want="c8x10 A4 Letter Legal Tabloid A3 SuperB A2 EngineeringC " ;;
	*) want="c8x10 A4 Letter Legal Tabloid A3 SuperB A2 EngineeringC A1 " ;;
      esac
      [ "$sizes" = "$want" ] || { echo "ppd-sizes: $d: sizes '$sizes', expected '$want'"; fail=1; } ;;
  esac
done

# The size the printer is told (ESC ( S, 1/720 in on the 9880): 24 x 18 in
# is 17280 x 12960, Letter 6120 x 7920.
ppd="$TMP/escp2-9880.ppd"
printf 'P5\n4 4\n255\n' > "$TMP/w.pgm"; head -c 16 /dev/zero >> "$TMP/w.pgm"
"$MKRASTER" --input "$TMP/w.pgm" --output "$TMP/2418.ras" --dpi 72 --page 1728x1296 --cspace W --bits 16 >/dev/null 2>&1 &&
"$MKRASTER" --input "$TMP/w.pgm" --output "$TMP/letter.ras" --dpi 72 --page 612x792 --cspace W --bits 16 >/dev/null 2>&1 ||
  { echo "ppd-sizes: mkraster failed"; exit 1; }
paper() { # ppd raster option -> hex of the ESC ( S parameters
  PPD=$1 PRINTER=ppd-sizes "$FILTER" 1 u t 1 "TirageCalSlot=Black Resolution=720dpi $3" "$2" 2>"$TMP/filter.err" |
    od -An -tx1 -v | tr -s ' \n' '  ' | sed -n 's/.*1b 28 53 08 00 \(.. .. .. .. .. .. .. ..\).*/\1/p'
}
check() { # label got want
  [ "$2" = "$3" ] || { echo "ppd-sizes: $1: ESC ( S '$2', expected '$3'"; sed 's/^/  /' "$TMP/filter.err" | grep -E 'ERROR|WARNING' | head -3; fail=1; }
}
check "Custom.1728x1296" "$(paper "$ppd" "$TMP/2418.ras" PageSize=Custom.1728x1296)" "80 43 00 00 a0 32 00 00"
check "media=Custom.24x18in" "$(paper "$ppd" "$TMP/2418.ras" media=Custom.24x18in)" "80 43 00 00 a0 32 00 00"
check "unlisted ARCHC_trans" "$(paper "$ppd" "$TMP/2418.ras" PageSize=ARCHC_trans)" "80 43 00 00 a0 32 00 00"
check "Letter" "$(paper "$ppd" "$TMP/letter.ras" PageSize=Letter)" "e8 17 00 00 f0 1e 00 00"

[ $fail = 0 ] && echo "ppd-sizes: $n PPDs list only the standard sizes that fit; custom sizes reach the printer"
exit $fail
