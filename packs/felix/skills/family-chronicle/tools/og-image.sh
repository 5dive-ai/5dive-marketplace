#!/usr/bin/env bash
# Link-preview picture (og:image, 1200×630) for a page, from a scan or photo on the site.
# og-image.sh <image> [<page.html>]     no page: the home page (index.html) and the full tree
# Only a picture WITHOUT names of the living (no handwritten family lists that include living people). Telegram caches previews: a new picture shows up later.
set -eu
. "$(dirname "$0")/lib.sh"
src=$(abs "$1"); page=${2:-index.html}
[ -f "$src" ] || { echo "no $src"; exit 2; }
command -v convert >/dev/null || { echo "no ImageMagick (convert)"; exit 2; }
name=og-${page%.html}.jpg
convert "$src" -resize 1200x630^ -gravity center -extent 1200x630 -quality 82 "$S/$name"; chmod a+r "$S/$name"
for p in "$page" $( [ -z "${2:-}" ] && echo "$TREE" ); do
  [ -f "$S/$p" ] && sed -i "s#\\(<meta property=\"og:image\" content=\"\\)[^\"]*\"#\\1$URL$name\"#" "$S/$p"
done
echo "OK: $S/$name → $page$( [ -z "${2:-}" ] && echo ", $TREE")"
