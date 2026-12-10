#!/usr/bin/env bash
# A new family branch: report, full-tree section, line in pages.conf, and its chapters on the site.
# FIRST branch (one-branch family): its chapters go on the home page between <!-- branch-chapters --> and
#   <!-- /branch-chapters --> (in place of the home tree), "Branches" is hidden; no <id>.html, no menu link, pages.conf → index.html.
# SECOND branch: first moves branch 1's chapters from index.html to <id1>.html (content kept), brings back "Branches"
#   with both cards; then, as for every later branch: <id>.html from the template, home card, link in every page menu.
# The first branch also removes the invented example cards (home) and the example full tree (section, or tree-data.js emptied).
# branch-add.sh <id in latin letters> "<Branch name, in the site's language>"   e.g. branch-add.sh smiths "The Smiths of Millbrook"
set -eu
. "$(dirname "$0")/lib.sh"
id=${1:-}; name=${2:-}
[[ "$id" =~ ^[a-z0-9-]+$ && -n "$name" ]] || { sed -n '8p' "$0"; exit 2; }
[ -f "$C" ] || { echo "No $C: run $H/setup.sh first"; exit 1; }
branches | grep -q "^$id|" && { echo "$id is already in $C"; exit 0; }
esc() { printf '%s' "$1" | sed 's/[&#/\]/\\&/g'; }
e=$(esc "$name"); IX=$S/index.html
r=reports/$id-report.md; [ -f "$F/$r" ] || printf '# %s: report\n\nEvery search is a new "## …" section (the hook counts every "## ").\n' "$name" > "$F/$r"
BT=$S/.branch-template.html; [ -f "$BT" ] || BT=$H/../site/branch.html

# perl over the whole file $1, result written back into the SAME file (owner and permissions unchanged)
pe() { local f=$1; shift; perl -0777 "$@" "$f" > "$S/.t" && [ -s "$S/.t" ] || { rm -f "$S/.t"; echo "FAILED editing $f"; exit 1; }
  cat "$S/.t" > "$f"; rm -f "$S/.t"; }
# the branch chapters of a page: between the branch-chapters markers
region() { perl -0777 -ne 'print $1 if /<!-- branch-chapters\b.*?-->[ \t]*\n(.*?)[ \t]*<!-- \/branch-chapters -->/s' "$1"; }
sids() { grep -o '<section[^>]* id="[^"]*"' | sed 's/.* id="//; s/"$//'; }     # section ids in stdin
# translated branch template made before the markers existed: mark its chapters once (who … up to the glossary)
if ! grep -q '<!-- /branch-chapters -->' "$BT"; then
  pe "$BT" -pe 's/^(<section[^>]* id="who")/<!-- branch-chapters -->\n$1/m; s/^(<section[^>]* id="glossary")/<!-- \/branch-chapters -->\n$1/m; s/(<section[^>]* )id="help"/$1id="ask"/; s/href="#help"/href="#ask"/'
  grep -q '<!-- /branch-chapters -->' "$BT" || { echo "$BT: no <section id=\"who\"> or id=\"glossary\": cannot mark the branch chapters"; exit 1; }
  echo "Marked the branch chapters in $BT (its help section is now id=\"ask\")."
fi

# menu: link to $1.html (name $2, escaped) in every page
menu() { for p in "$S"/*.html; do grep -q "href=\"$1.html\"" "$p" || sed -i "s#<!--/nav-->#<a href=\"$1.html\">$2</a><!--/nav-->#" "$p"; done; }
# branch page $1.html (name $2, escaped): template (translated copy in the site if present) + the home menu, own link highlighted
mkpage() { NAV=$(grep -m1 '<nav class="fnav">' "$IX" | sed 's/ class="cur"//') \
  awk '/<nav class="fnav">/{print ENVIRON["NAV"]; next}{print}' "$BT" \
  | sed "s/BRANCH_ID/$1/g; s/BRANCH_NAME/$2/g; s#<a href=\"$1.html\">#<a class=\"cur\" href=\"$1.html\">#" > "$S/$1.html"
  if [ -n "$URL" ]; then sed -i "s#SITE_URL#$URL#g" "$S/$1.html"; else sed -i '/SITE_URL/d' "$S/$1.html"; fi; }  # no address: no og:url/og:image
# <template id="<name>"> content from a page (the site's translated copy first, else the skill's template), filled for
# branch $TID (name $TE, page $TPG); only a line that STARTS with the tag counts (a comment mentioning it does not)
tpl() { local x; x=$(awk -v t="<template id=\"$1\">" '!f && $0 ~ "^[ \t]*" t {f=1; $0=substr($0,index($0,t)+length(t))} f{ if (sub(/<\/template>.*/,"")) {print; exit} print }' "$2")
  [ -n "$x" ] || x=$(tpl_skill "$1" "$3"); printf '%s' "$x" | sed "s/BRANCH_ID\.html/$TPG/g; s/BRANCH_ID/$TID/g; s/BRANCH_NAME/$TE/g"; }
tpl_skill() { awk -v t="<template id=\"$1\">" '!f && $0 ~ "^[ \t]*" t {f=1; $0=substr($0,index($0,t)+length(t))} f{ if (sub(/<\/template>.*/,"")) {print; exit} print }' "$H/../site/$2"; }
# insert $SNIP before the line holding the end comment $1 in file $2 (same file: owner and permissions unchanged)
put() { awk -v m="$1" 'index($0,m){print ENVIRON["SNIP"]}{print}' "$2" > "$S/.t" && cat "$S/.t" > "$2" && rm -f "$S/.t"; }
# full tree as data (the tree page loads tree-data.js): no HTML section. A demo tree-data.js (the invented example)
# becomes an empty skeleton, its translated ui block kept; the agent adds the branch's people and a tree entry.
TD=$S/tree-data.js
uses_data() { grep -q 'tree-data\.js' "$S/$TREE" 2>/dev/null; }
tree_data() {
  if [ -f "$TD" ] && grep -q '"demo": *true' "$TD"; then
    python3 -I -c '
import json, re, sys
p = sys.argv[1]; t = open(p, encoding="utf-8").read()
m = re.search(r"^\s*window\.FAMILY\s*=\s*", t, re.M)
d, _ = json.JSONDecoder().raw_decode(t, m.end())
if d.get("demo") is True:
    ui = json.dumps(d.get("ui", {}), ensure_ascii=False, indent=1).replace("\n", "\n ")
    out = t[:m.start()] + "window.FAMILY = {\n \"ui\": " + ui + ",\n \"colors\": {},\n \"trees\": [],\n \"people\": {}\n};\n"
    with open(p, "w", encoding="utf-8") as fh:   # same file: owner and permissions unchanged
        fh.write(out)
' "$TD" || { echo "FAILED: $TD is not valid tree data (strict JSON after window.FAMILY =): fix it, then re-run"; exit 1; }
    echo "Full tree: the invented example in tree-data.js is gone (empty skeleton, the translated ui block kept)."
  fi
  grep -q "\"$TID\"" "$TD" 2>/dev/null || echo "Full tree: add the $TID people to $TD (n, y, s, src + docs for every document, f/m, r, sib, o, note) and a tree with \"id\": \"$TID\" (or \"$TID\" in an existing tree's \"alias\"), then check the file (SKILL.md, Trees)."
  grep -q 'class="dt-mini"[^>]* data-demo' "$S/$TPG" 2>/dev/null && echo "Short tree: on $TPG set data-root of the dt-mini to this branch's main person (or \"husband id,wife id\") from $TD and remove its data-demo."
  return 0
}
# section on the full tree: from <template id="branch-section"> in the tree page (its words are in the site's language)
tree_sec() { uses_data && { tree_data; return 0; }
  grep -q "id=\"$TID\"" "$S/$TREE" && return 0
  SNIP="  $(tpl branch-section "$S/$TREE" tree.html)" put '<!-- /branches -->' "$S/$TREE"
  grep -q "id=\"$TID\"" "$S/$TREE" || SNIP="  $(tpl branch-section "$S/$TREE" tree.html)" put '<!-- /ветки -->' "$S/$TREE"
  sed -i '/<section[^>]* data-demo[ >=]/,/<\/section>/d' "$S/$TREE"; }       # the invented example section goes
# card on the home page "Branches": from <template id="branch-card"> in index.html, before <!-- /branch-cards -->
card() { if grep -q '<!-- /branch-cards -->' "$IX" && ! grep -q "data-branch=\"$TID\"" "$IX"; then
  SNIP="    $(tpl branch-card "$IX" index.html)" put '<!-- /branch-cards -->' "$IX"
  sed -i '/class="bcard"[^>]* data-demo[ >=]/d' "$IX"; fi; }                 # the invented example cards go

nb=$(branches | grep -c . || true)
single=; if [ "$nb" -eq 0 ]; then
  if grep -q '<!-- branch-chapters' "$IX" && grep -q '<!-- /branch-chapters -->' "$IX"; then single=1
  else echo "index.html has no branch-chapters markers (a site made before one-branch mode): $id gets its own page as before."; fi
fi

# ---- the second branch: branch 1 leaves the home page for its own page ----
IFS='|' read -r id1 rep1 pg1 _ <<<"$(branches | head -1)"
if [ "$nb" -eq 1 ] && [ "$pg1" = index.html ]; then
  n1=$(sed -n 's/^[ \t]*<!-- branch-chapters: [a-z0-9-]* | \(.*\) -->$/\1/p' "$IX" | head -1)
  [ -n "$n1" ] || n1=$(sed -n '1s/^# \(.*\): report$/\1/p' "$(abs "$rep1")"); n1=${n1:-$id1}; e1=$(esc "$n1")
  R1=$(region "$IX"); [ -n "$R1" ] || { echo "index.html: nothing between the branch-chapters markers; move $id1 by hand first"; exit 1; }
  moved=$(sids <<<"$R1" | tr '\n' ' '); mv=$(sids <<<"$R1" | grep -vx tree | paste -sd'|')
  menu "$id1" "$e1"; mkpage "$id1" "$e1"
  # its chapters as they are on the home page, plus copies of the home "In short", glossary and "updated" date
  INS=$(perl -0777 -ne 'print $1 if /(<section[^>]* id="in-short".*?<\/section>)/s' "$IX")
  GLO=$(perl -0777 -ne 'print $1 if /(<section[^>]* id="glossary".*?<\/section>)/s' "$IX")
  TM=$(grep -o -m1 '<time datetime="[^"]*">[^<]*</time>' "$IX" | head -1)
  TR=$(perl -0777 -ne 'print $1 if /(<section[^>]* id="tree".*?<\/section>)/s' <<<"$R1" | sed "s#tree\.html\#$id1\"#tree.html\"#")
  export R1 INS GLO TM TR MV="$mv" I1="$id1" P1="$id1.html"
  pe "$S/$id1.html" -pe 's{<!-- branch-chapters\b.*?-->.*?<!-- /branch-chapters -->}{<!-- branch-chapters -->\n$ENV{R1}\n<!-- /branch-chapters -->}s;
    $ENV{INS} ne "" and s{<section[^>]* id="in-short".*?</section>}{$ENV{INS}}s;
    $ENV{GLO} ne "" and s{<section[^>]* id="glossary".*?</section>}{$ENV{GLO}}s;
    $ENV{TM} ne "" and s{<time datetime="[^"]*">[^<]*</time>}{$ENV{TM}}'
  # home page: its own tree back (branch 1's tree as it is), "Branches" shown again, the contents line as before
  pe "$IX" -pe 's{<!-- branch-chapters\b.*?-->.*?<!-- /branch-chapters -->}{<!-- branch-chapters -->\n$ENV{TR}\n<!-- /branch-chapters -->}s;
    s{(<section[^>]* id="branches"[^>]*?) hidden\b}{$1}; s{<!--toc-home:(.*?)-->.*?<!--/toc-home-->}{$1}s'
  # links to the moved chapters: "#story" on the home page, "index.html#story" anywhere → <id1>.html#story
  for p in "$S"/*.html; do [ "$p" = "$S/$id1.html" ] && continue
    if [ "$p" = "$IX" ]; then pe "$p" -pe 's{href="(?:index\.html)?#($ENV{MV})"}{href="$ENV{P1}#$1"}g'
    else pe "$p" -pe 's{href="index\.html#($ENV{MV})"}{href="$ENV{P1}#$1"}g'; fi; done
  pe "$S/$TREE" -pe 's{(<section[^>]* id="\Q$ENV{I1}\E".*?</section>)}{(my $x=$1) =~ s/href="index\.html"/href="$ENV{P1}"/g; $x}se'
  # tree-data.js: with one branch every tree link to the home page is branch 1's ("links": [["…", "index.html#story"]])
  if uses_data && [ -f "$TD" ]; then pe "$TD" -pe 's{"index\.html(#(?:$ENV{MV}))?"}{"$ENV{P1}$1"}g; s{"index\.html"}{"$ENV{P1}"}g'; fi
  nn=0; N=$S/$NEWS; if [ -f "$N" ]; then
    q='map(if .branch==$b and ((.href // "")|test($re)) then .href = $p + ((.href // "")|sub("^(index\\.html)?";"")) else . end)'
    re="^(index\\.html)?(#($mv))?\$"
    nn=$(jq --arg b "$id1" --arg re "$re" '[.[] | select(.branch==$b and ((.href // "")|test($re)))] | length' "$N")
    if [ "$nn" -gt 0 ]; then jq --arg b "$id1" --arg p "$id1.html" --arg re "$re" "$q" "$N" > "$S/.t" && jq -e 'type=="array"' "$S/.t" >/dev/null && cat "$S/.t" > "$N"; rm -f "$S/.t"; fi
  fi
  pe "$C" -pe 's{^(branch=\Q$ENV{I1}\E\|[^|\n]*\|)index\.html\|}{$1$ENV{P1}|}m'
  TID=$id1 TE=$e1 TPG=$id1.html; card
  echo "SPLIT: $id1 ($n1) moved off the home page into $id1.html: chapters $moved+ copies of the home In short, Glossary and \"updated\" date."
  echo "  index.html: \"Branches\" shown again with a card for $id1, home tree = $id1's tree, contents line restored;"
  echo "  links to the moved chapters now open $id1.html (pages; news.json: $nn line(s)); full tree: $id1's link → $id1.html; $C: $id1 → $id1.html."
  echo "  CHECK: $id1.html cover line and picture (still the template's example), home cover line and \"In short\" now for two branches,"
  echo "  the newest-story link, the home tree, both cards (place line, two sentences), the menu on every page."
fi

TID=$id TE=$e
if [ -n "$single" ]; then
  TPG=index.html
  RB=$(region "$BT" | sed "s/BRANCH_ID\.html/index.html/g; s/BRANCH_ID/$id/g; s/BRANCH_NAME/$e/g")
  DB=$(grep -o -m1 'data-bot="[^"]*"' "$IX" | head -1)      # the home's bot link for the chapters' invite block
  [ -n "$DB" ] && RB=$(sed "s#data-bot=\"[^\"]*\"#$(esc "$DB")#" <<<"$RB")
  rids=$(sids <<<"$RB" | paste -sd'|')
  TL=$(grep -m1 '<nav class="toc"' "$BT" | grep -oE "<a href=\"#($rids)\">[^<]*</a>" | tr -d '\n' || true)
  export RB TL MK="<!-- branch-chapters: $id | ${name//--/-} -->"
  # chapters in place of the home tree; "Branches" hidden; contents line: Branches + Tree kept in a comment for the split
  pe "$IX" -pe 's{<!-- branch-chapters\b.*?-->.*?<!-- /branch-chapters -->}{$ENV{MK}\n$ENV{RB}\n<!-- /branch-chapters -->}s;
    s{(<section[^>]* id="branches"(?![^>]* hidden\b)[^>]*?)>}{$1 hidden>};
    s{(<nav class="toc"[^\n]*)}{my $l=$1; my $st=""; $st.=$1 if $l=~s{(<a href="#branches">.*?</a>)}{\x01}; $st.=$1 if $l=~s{(<a href="#tree">.*?</a>)}{};
      my $in="<!--toc-home:$st-->$ENV{TL}<!--/toc-home-->"; $l=~s{\x01}{$in} or $l=~s{(<a href="#in-short">.*?</a>)}{$1$in}; $l}e'
  sed -i '/class="bcard"[^>]* data-demo[ >=]/d' "$IX"                        # the invented example cards go
  tree_sec
  pg=index.html
else
  TPG=$id.html; menu "$id" "$e"; mkpage "$id" "$e"; tree_sec; card; pg=$id.html
fi
echo "branch=$id|$r|$pg|$TREE#$id" >> "$C"
mkdir -p "$A"; rstate "$F/$r" > "$A/$id"
chmod -R a+rX "$S"
if [ -n "$single" ]; then
  echo "OK: branch $id → its chapters on the home page (one branch: no $id.html, no menu link; $C: $pg), $TREE#$id, $r."
  echo "Next: rewrite every example block (data-demo) on index.html from the wiki: the newest story, cover line, \"In short\", \"Who they were\", tree, story, timeline."
  echo "The next branch-add.sh moves these chapters to $id.html."
else
  echo "OK: branch $id → $S/$id.html, $TREE#$id, home card, $r."
  echo "Next: rewrite every example block (data-demo) on $id.html and the new home card from the wiki: \"In short\", tree, story, timeline."
fi
