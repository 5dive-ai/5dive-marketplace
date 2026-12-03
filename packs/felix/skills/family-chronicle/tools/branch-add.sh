#!/usr/bin/env bash
# A new family branch: report, page from the template, full-tree section, home-page card, link in every page menu, line in pages.conf.
# The first branch also removes the invented example cards (home) and the example section (full tree).
# branch-add.sh <id in latin letters> "<Branch name, in the site's language>"   e.g. branch-add.sh smiths "The Smiths of Millbrook"
set -eu
. "$(dirname "$0")/lib.sh"
id=${1:-}; name=${2:-}
[[ "$id" =~ ^[a-z0-9-]+$ && -n "$name" ]] || { sed -n '4p' "$0"; exit 2; }
[ -f "$C" ] || { echo "No $C: run $H/setup.sh first"; exit 1; }
branches | grep -q "^$id|" && { echo "$id is already in $C"; exit 0; }
e=$(printf '%s' "$name" | sed 's/[&#/\]/\\&/g')
r=reports/$id-report.md; [ -f "$F/$r" ] || printf '# %s: report\n\nEvery search is a new "## …" section (the hook counts every "## ").\n' "$name" > "$F/$r"
# menu: link in every existing page
for p in "$S"/*.html; do grep -q "href=\"$id.html\"" "$p" || sed -i "s#<!--/nav-->#<a href=\"$id.html\">$e</a><!--/nav-->#" "$p"; done
# branch page: template (translated copy in the site if present) + the home menu, own link highlighted
BT=$S/.branch-template.html; [ -f "$BT" ] || BT=$H/../site/branch.html
NAV=$(grep -m1 '<nav class="fnav">' "$S/index.html" | sed 's/ class="cur"//') \
  awk '/<nav class="fnav">/{print ENVIRON["NAV"]; next}{print}' "$BT" \
  | sed "s/BRANCH_ID/$id/g; s/BRANCH_NAME/$e/g; s#SITE_URL#$URL#g; s#<a href=\"$id.html\">#<a class=\"cur\" href=\"$id.html\">#" > "$S/$id.html"
# <template id="<name>"> content from a page (the site's translated copy first, else the skill's template);
# only a line that STARTS with the tag counts (a comment mentioning it does not)
tpl() { local x; x=$(awk -v t="<template id=\"$1\">" '!f && $0 ~ "^[ \t]*" t {f=1; $0=substr($0,index($0,t)+length(t))} f{ if (sub(/<\/template>.*/,"")) {print; exit} print }' "$2")
  [ -n "$x" ] || x=$(tpl_skill "$1" "$3"); printf '%s' "$x" | sed "s/BRANCH_ID/$id/g; s/BRANCH_NAME/$e/g"; }
tpl_skill() { awk -v t="<template id=\"$1\">" '!f && $0 ~ "^[ \t]*" t {f=1; $0=substr($0,index($0,t)+length(t))} f{ if (sub(/<\/template>.*/,"")) {print; exit} print }' "$H/../site/$2"; }
# insert $SNIP before the line holding the end comment $1 in file $2 (same file: owner and permissions unchanged)
put() { awk -v m="$1" 'index($0,m){print ENVIRON["SNIP"]}{print}' "$2" > "$S/.t" && cat "$S/.t" > "$2" && rm -f "$S/.t"; }
# section on the full tree: from <template id="branch-section"> in the tree page (its words are in the site's language)
if ! grep -q "id=\"$id\"" "$S/$TREE"; then
  SNIP="  $(tpl branch-section "$S/$TREE" tree.html)" put '<!-- /branches -->' "$S/$TREE"
  grep -q "id=\"$id\"" "$S/$TREE" || SNIP="  $(tpl branch-section "$S/$TREE" tree.html)" put '<!-- /ветки -->' "$S/$TREE"
  sed -i '/<section[^>]* data-demo[ >=]/,/<\/section>/d' "$S/$TREE"        # the invented example section goes
fi
# card on the home page "Branches": from <template id="branch-card"> in index.html, before <!-- /branch-cards -->
if grep -q '<!-- /branch-cards -->' "$S/index.html" && ! grep -q "data-branch=\"$id\"" "$S/index.html"; then
  SNIP="    $(tpl branch-card "$S/index.html" index.html)" put '<!-- /branch-cards -->' "$S/index.html"
  sed -i '/class="bcard"[^>]* data-demo[ >=]/d' "$S/index.html"            # the invented example cards go
fi
echo "branch=$id|$r|$id.html|$TREE#$id" >> "$C"
mkdir -p "$A"; rstate "$F/$r" > "$A/$id"
[ -n "$URL" ] || sed -i '/SITE_URL/d' "$S/$id.html"   # no site address: no og:url/og:image
chmod -R a+rX "$S"
echo "OK: branch $id → $S/$id.html, $TREE#$id, home card, $r."
echo "Next: rewrite every example block (data-demo) on $id.html and the new home card from the wiki: \"In short\", tree, story, timeline."
