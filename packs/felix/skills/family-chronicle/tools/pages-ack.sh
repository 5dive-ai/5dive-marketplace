#!/usr/bin/env bash
# Mark findings as moved onto the pages (for pages-check.sh). Never without actually moving them.
# pages-ack.sh <branch|memories|all> --seen          moved, and looked at a phone-width screenshot
# pages-ack.sh <branch|memories|all> --nothing "why" nothing to move from the new section (goes to the log)
# pages-ack.sh <branch> --seen --tree-unchanged "why"   moved to the branch page, but the full tree rightly stays as it is
#   (a namesake not proven to be kin, a record about someone already on the tree): the reason goes to the log
# Before marking it checks: the branch page and the full tree were edited after the report, the header has "updated <today>",
# no names of the living (living.txt), no invented example blocks (data-demo), every "document" in tree-data.js linked (docs),
# page hygiene clean (pages-lint.py: junk phrases, dated memory labels, versions over 100%, ~5% leftovers; also for --nothing);
# warns about old units without conversion and stale "doesn't add up".
set -u
. "$(dirname "$0")/lib.sh"
what=${1:-}; flag=${2:-}; why=${3:-}; notree=
case "$flag" in
  --seen) if [ "$why" = --tree-unchanged ]; then notree=${4:-}; why="tree unchanged: $notree"
            [ -n "$notree" ] || { echo "--tree-unchanged \"why\""; exit 2; }; fi ;;
  --nothing) [ -n "$why" ] || { echo "--nothing \"why\""; exit 2; } ;;
  *) sed -n '2,10p' "$0"; exit 2 ;; esac
[ -f "$C" ] || { echo "No $C: run $H/setup.sh"; exit 1; }
mkdir -p "$A"; d=$(today); bad=0
log() { echo "$(date -u '+%F %T') $*" >> "$A/log"; }

ids=$what; [ "$what" = all ] && ids="$(branches | cut -d'|' -f1) memories"
pages=$(cd "$S" 2>/dev/null && ls *.html "$NEWS" tree-data.js 2>/dev/null)   # tree-data.js: the full tree as data (newer sites)

# shared look: template fixes (style.css, site.js, news.js) reach this site on every update
[ "$flag" = --seen ] && "$H/site-refresh.sh" "$S"
app_link
# names of the living on the pages: refuse for every branch at once
if [ "$flag" = --seen ] && [ -n "$pages" ]; then
  hits=$(cd "$S" && living_hits $pages)
  [ -n "$hits" ] && { echo "REFUSED: names of the living on the pages (living.txt), remove them:"; echo "$hits" | cut -c1-200; exit 1; }
fi
# the template's invented example family (data-demo blocks, "demo" feed lines): refuse until replaced or deleted
if [ "$flag" = --seen ] && [ -n "$pages" ]; then
  dh=$(cd "$S" && demo_hits $pages)
  [ -n "$dh" ] && { echo "REFUSED: invented example blocks still on the pages: rewrite each with the family's own (from the wiki) or delete it:"; echo "$dh" | head -40; exit 1; }
fi

# page hygiene (pages-lint.py, owner 11.12): refused for every branch while any problem is left, --nothing too
jh=$(junk_hits)
[ -n "$jh" ] && { echo "REFUSED: page hygiene, $(printf '%s\n' "$jh" | wc -l) problem(s): remove or rewrite each (dropped versions, research chatter, dates on memory labels, versions over 100%, ~5% leftovers); keep family memory and documents; an intentional exception gets data-keep=\"<reason>\" on its element:"; echo "$jh" | cut -c1-200 | head -40; exit 1; }

# full tree data: a "document" label without a link to the record (docs) is refused, the same for every branch
if [ "$flag" = --seen ]; then
  nd=$(doc_nolink)
  [ -n "$nd" ] && { echo "REFUSED: labelled \"document\" in tree-data.js but no link to the record: add docs [[\"what the record is\", \"link\"]] (scan, archive viewer, index search URL, or the branch page Source line <page>#src-…), or relabel src \"mem\" / \"ver\":"; echo "$nd" | sed 's/^/  /' | head -40; exit 1; }
fi

for id in $ids; do
  if [ "$id" = memories ]; then
    date +%s > "$A/memories"; touch "$A/memories"; log "memories $flag $why"; echo "memories: accepted"; continue
  fi
  line=$(branches | grep "^$id|") || { echo "$id: not in $C"; bad=1; continue; }
  IFS='|' read -r _ rep page anchor <<<"$line"; r=$(abs "$rep"); p=$S/$page; t=$S/${anchor%%#*}
  grep -q 'tree-data\.js' "$t" 2>/dev/null && [ -f "$S/tree-data.js" ] && t=$S/tree-data.js   # people live in the data file
  if [ "$flag" = --seen ]; then
    err=""
    [ "$(mtime "$p")" -ge "$(mtime "$r")" ] || err+=" page $page not edited after the report;"
    [ -n "$notree" ] || [ "$(mtime "$t")" -ge "$(mtime "$r")" ] || err+=" full tree $(basename "$t") not edited after the report (new people? if the tree rightly stays as it is: --seen --tree-unchanged \"why\");"
    grep -q "datetime=\"$d\"" "$p" || err+=" header of $page lacks \"updated $d\" (<time datetime=\"$d\">);"
    # "Interesting facts" (owner-required chapter): the section must be there with at least one real card
    if ! grep -q 'id="facts"' "$p"; then err+=" $page has no \"Interesting facts\" section (id=\"facts\"): put it back from the template;"
    elif ! awk '/id="facts"/{f=1} f&&/<\/section>/{exit} f' "$p" | grep -q 'class="card'; then err+=" \"Interesting facts\" on $page has no real card yet: write at least one from the wiki;"; fi
    if [ -n "$err" ]; then echo "$id: REFUSED:$err"; echo "  move it, or: pages-ack.sh $id --nothing \"why\""; bad=1; continue; fi
    [ "$(mtime "$S/$NEWS")" -ge "$(mtime "$r")" ] || echo "$id: nothing new in the feed: right only if there was no finding (\"nothing found\" is not news)"
  fi
  rstate "$r" > "$A/$id"; log "$id $(cat "$A/$id") $flag $why"; echo "$id: accepted ($(cut -d' ' -f1 "$A/$id") sections)"
done

[ -n "$pages" ] && { s=$(lint_soft $pages); [ -n "$s" ] && { echo "Check:"; echo "$s"; }; }
[ -n "$URL" ] && [ "$flag" = --seen ] && echo "Site: $(curl -s -o /dev/null -w '%{http_code}' "$URL") $URL"
"$H/history.sh" commit "moved to pages: $*" >/dev/null 2>&1 || true
exit $bad
