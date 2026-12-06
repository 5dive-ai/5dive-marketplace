#!/usr/bin/env bash
# Read an unindexed register page by page, cheaply: from a FULL-resolution frame (FamilySearch: Download → "JPG Only";
# other viewers: the original image, never a screenshot) cut the column you need (surnames, house numbers), optionally
# rotate it, cut it into N pieces along its length and set the pieces side by side: one picture, readable at once.
# Field-tested 12.2026: a parish year of 135 entries read in 7 pictures instead of ~40 screenshots.
# scan-strips.sh <frame.jpg> --col=<x>,<width> [--rows=<y>,<height>] [--strips=4] [--rotate=0|90|-90|180] [-o out.png]
#   x, width, y, height in pixels of the full frame, or in % ("--col=12%,9%"). Several frames: run it once per frame.
#   Find the column once on the first frame (look at it shrunk), then reuse the same numbers for the whole book.
set -eu
in=${1:-}; [ -f "$in" ] || { sed -n '6,8p' "$0"; exit 2; }; shift
col=; rows=; n=4; rot=0; out=
while [ $# -gt 0 ]; do case $1 in
  --col=*) col=${1#*=};; --rows=*) rows=${1#*=};; --strips=*) n=${1#*=};; --rotate=*) rot=${1#*=};;
  -o) out=$2; shift;; -o*) out=${1#-o};; *) echo "unknown: $1"; exit 2;; esac; shift; done
[ -n "$col" ] || { echo "--col=<x>,<width> is required"; exit 2; }
command -v convert >/dev/null || { echo "ImageMagick (convert) is needed"; exit 1; }
out=${out:-${in%.*}-strips.png}
read -r W Hh < <(identify -format '%w %h\n' "$in" | head -1)
px() { case $1 in *%) echo $(( ${1%\%} * $2 / 100 ));; *) echo "$1";; esac; }
x=$(px "${col%,*}" "$W"); w=$(px "${col#*,}" "$W"); y=0; h=$Hh
[ -n "$rows" ] && { y=$(px "${rows%,*}" "$Hh"); h=$(px "${rows#*,}" "$Hh"); }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
convert "$in" -crop "${w}x${h}+${x}+${y}" +repage -rotate "$rot" "$tmp/col.png"
read -r cw ch < <(identify -format '%w %h\n' "$tmp/col.png")
if [ "$ch" -ge "$cw" ]; then   # tall column: cut across its height, pieces side by side
  convert "$tmp/col.png" -crop "x$(( (ch + n - 1) / n ))" +repage "$tmp/p-%02d.png"
  convert "$tmp"/p-*.png -bordercolor white -border 6 +append "$out"
else                           # wide band: cut across its width, pieces stacked
  convert "$tmp/col.png" -crop "$(( (cw + n - 1) / n ))x" +repage "$tmp/p-%02d.png"
  convert "$tmp"/p-*.png -bordercolor white -border 6 -append "$out"
fi
echo "$out ($(identify -format '%wx%h' "$out"), $n strips from ${w}x${h}+${x}+${y} of $in)"
