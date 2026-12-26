#!/usr/bin/env bash
# The look is shared: copy the template's style.css, site.js, news.js, invite.js, tree-chart.js, tree-fan.js over the site's copies when they differ,
# so a fix to the template reaches every family's site. The site's pages, pictures, news.json and tree-data.js are never touched.
# A site with its own design on purpose (a test or mock-up): create <site>/.own-design and it is left alone.
# site-refresh.sh [<site dir>]   (default: site_dir from pages.conf). Run by setup.sh and pages-ack.sh --seen.
set -u
. "$(dirname "$0")/lib.sh"
D=${1:-$S}; T=$H/../site
[ -d "$D" ] && [ -f "$D/index.html" ] || { echo "site-refresh: no site at $D"; exit 0; }
[ -e "$D/.own-design" ] && { echo "site-refresh: $D has its own design (.own-design), left alone"; exit 0; }
n=0
for f in style.css site.js news.js invite.js tree-chart.js tree-fan.js; do
  [ -f "$T/$f" ] || continue
  if [ ! -f "$D/$f" ] || ! cmp -s "$T/$f" "$D/$f"; then
    if [ -f "$D/$f" ]; then mkdir -p "$F/.backup"; cp "$D/$f" "$F/.backup/$f.$(date +%Y%m%d-%H%M%S)"; fi
    cat "$T/$f" > "$D/$f"; chmod a+r "$D/$f"; n=$((n+1)); echo "site-refresh: $f updated from the template"
  fi
done
# sites made before the fan view: its words are missing, so the page does not show it yet
[ -f "$D/tree-data.js" ] && ! grep -q '"fan": *{' "$D/tree-data.js" \
  && echo "site-refresh: the full tree can also be a FAN. To switch it on, copy the \"fan\" block of \"ui\" from $T/tree-data.js into $D/tree-data.js and translate its words into the site's language."
[ "$n" -eq 0 ] || echo "site-refresh: $n shared file(s) refreshed in $D (old copies in $F/.backup/)"
exit 0
