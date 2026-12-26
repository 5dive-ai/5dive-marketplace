# Shared by pages-check / pages-ack / news-add / branch-add. Include: . "$(dirname "$0")/lib.sh"
export LC_ALL=C.UTF-8
H=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)                 # tools folder
F=${FAMILY_DIR:-$(cat "$HOME/.letopisets-family-dir" 2>/dev/null || echo "$HOME/family")}
C=$F/pages.conf; A=$F/.pages-ack
cget() { sed -n "s/^$1=//p" "$C" 2>/dev/null | head -1 | sed 's/[[:space:]]\+#.*//; s/[[:space:]]*$//'; }
abs() { case $1 in /*) echo "$1";; *) echo "$F/$1";; esac; }
branches() { sed -n 's/^branch=//p' "$C" 2>/dev/null; }          # id|report|page|anchor
S=$(abs "$(cget site_dir)"); URL=$(cget site_url); TZN=$(cget tz); TZN=${TZN:-UTC}
TREE=$(cget tree); TREE=${TREE:-tree.html}; NEWS=$(cget news); NEWS=${NEWS:-news.json}
GED=$(cget gedcom); GED=${GED:-drevo.ged}                       # full-tree GEDCOM download (gedcom-export.py)
today() { TZ=$TZN date +%F; }
# My apps: the pack app's site/ link to the family site. A pack update or a lost link shows the example family again
# (owner-seen 12.2026): re-create it, silently, whenever a page tool runs. Never replaces a real folder.
app_link() { local a=${FAMILY_APP_DIR:-$HOME/apps/family}; [ -d "$a" ] && [ -d "$S" ] || return 0
  if [ ! -e "$a/site" ] || { [ -L "$a/site" ] && [ "$(readlink "$a/site")" != "$S" ]; }; then ln -sfn "$S" "$a/site" 2>/dev/null && echo "My apps: the family app's link to the site was missing, re-made ($a/site → $S)"; fi; return 0; }
# report state: number of ALL "## " headings + short hash of the text
rstate() { [ -f "$1" ] && echo "$(grep -c '^## ' "$1") $(sha256sum < "$1" | cut -c1-16)" || echo "0 -"; }
mtime() { stat -c %Y "$1" 2>/dev/null || echo 0; }
# names of the living (living.txt: "Name Surname" per line, owner first) → matches in files
living_hits() { local L=$F/living.txt; [ -s "$L" ] || return 0
  grep -hv '^\s*#' "$L" | sed '/^\s*$/d' > "$F/.living.tmp"; [ -s "$F/.living.tmp" ] || return 0
  grep -HniwFf "$F/.living.tmp" "$@" 2>/dev/null; rm -f "$F/.living.tmp"; }
# soft page checks: old units without a conversion, stale "doesn't add up" (Russian and English wording)
lint_soft() { ( cd "$S" || exit 0
  grep -HnE '[0-9][^<]{0,12}(десятин|дес\.|сажен|верст|аршин|пуд|морг|волок|desyatin|sazhen|versts?|arshin|morgs?|włók|wlok)' "$@" 2>/dev/null \
    | grep -vE '\([^)]*[0-9][^)]*(га|км|м|кг|ha|km|m|kg)\b' | sed 's/^/  old unit without conversion (add ha\/km in brackets): /' | cut -c1-220
  grep -HniE 'не сходится|противореч|does(n.t| not) add up|contradict' "$@" 2>/dev/null \
    | sed 's/^/  "doesn.t add up": resolved by newer data? Then rewrite the line: /' | cut -c1-220 ); }
# invented example blocks of the template (attribute data-demo) still on the pages; HTML comments and <template> skipped.
# news.json: lines with "demo": true; tree-data.js: "demo": true (the example full tree). Prints file:line: text
demo_hits() { local f; for f in "$@"; do case $f in
  *.json) jq -r --arg f "$f" 'to_entries[]? | select(.value.demo == true) | "\($f): example line: \(.value.title)"' "$f" 2>/dev/null ;;
  *.js) grep -n -m1 '"demo": *true' "$f" 2>/dev/null | sed "s#^\([0-9]*\):.*#$f:\1: the invented example full tree (branch-add.sh empties it, or put the family's own people in)#" ;;
  *) awk -v f="$f" '{ s=$0
      if (c) { i=index(s,"-->"); if (!i) next; s=substr(s,i+3); c=0 }
      while ((i=index(s,"<!--"))) { r=substr(s,i+4); j=index(r,"-->"); if (j) s=substr(s,1,i-1) substr(r,j+3); else { s=substr(s,1,i-1); c=1; break } }
      if (s ~ /<template[ >]/) t=1
      if (!t && s ~ /data-demo([ >=]|$)/) { x=$0; gsub(/^[ \t]+/,"",x); print f ":" FNR ": " substr(x,1,110) }
      if (s ~ /<\/template>/) t=0 }' "$f" ;;
  esac; done; }
# tree-data.js: every person labelled "document" (src "doc", or no src) needs docs with a link to the record (owner's
# rule: a "document" label is a link or a footnote, never bare). Prints "id: name" per fault; nothing = fine.
doc_nolink() { local d=${1:-$S/tree-data.js}; [ -f "$d" ] || return 0
  python3 -I -c '
import json, re, sys
t = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"^\s*window\.FAMILY\s*=\s*", t, re.M)
if not m: print("tree-data.js: no line starting with window.FAMILY ="); sys.exit()
try: d, _ = json.JSONDecoder().raw_decode(t, m.end())
except ValueError as e: print("tree-data.js is not strict JSON after window.FAMILY = (%s)" % e); sys.exit()
if d.get("demo") is True: sys.exit()
for k, p in (d.get("people") or {}).items():
    if (p.get("src") or "doc") == "doc" and not [x for x in (p.get("docs") or []) if isinstance(x, list) and len(x) > 1 and x[1]]:
        print("%s: %s" % (k, p.get("n", "")))
' "$d"; }
# downloads that fell behind (owner-tested 12.2026: five new ancestors were on the tree, but not in the files relatives
# download): the GEDCOM older than tree-data.js, a wiki archive (wiki-export.py, names in wiki/.export-name*) older than
# the newest wiki page. Only files that were made once; the example tree is skipped. Prints the command for each.
downloads_stale() { local n z b
  [ -f "$S/$GED" ] && [ "$S/tree-data.js" -nt "$S/$GED" ] && ! grep -q '"demo": *true' "$S/tree-data.js" \
    && echo "$GED is older than tree-data.js: $H/gedcom-export.py"
  for n in "$F"/wiki/.export-name*; do [ -f "$n" ] || continue; z=$S/$(cat "$n"); [ -f "$z" ] || continue
    [ -n "$(find "$F/wiki" -name '*.md' -newer "$z" -print -quit)" ] || continue
    b=${n##*/.export-name}; b=${b#-}
    echo "$(basename "$z") is older than the wiki: python3 -I $H/wiki-export.py --family $F${b:+ --branch $b}"; done; return 0; }
# people on the full tree with only ONE parent: the other is often already named in a record we hold (owner-tested
# 12.2026: "why is his mother missing?" — her name stood in his baptism record). Skipped: ids listed in
# $F/tree-gaps-checked.txt ("id | why unknown, which record would tell | date"). Prints "id: name: no mother|father".
tree_gaps() { local d=$S/tree-data.js; [ -f "$d" ] || return 0
  python3 -I -c '
import json, os, re, sys
t = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r"^\s*window\.FAMILY\s*=\s*", t, re.M)
if not m: sys.exit()
try: d, _ = json.JSONDecoder().raw_decode(t, m.end())
except ValueError: sys.exit()
if d.get("demo") is True: sys.exit()
ok = set()
if os.path.exists(sys.argv[2]):
    ok = {l.split("|")[0].strip() for l in open(sys.argv[2], encoding="utf-8") if not l.startswith("#")}
for k, p in (d.get("people") or {}).items():
    if k not in ok and bool(p.get("f")) != bool(p.get("m")):
        print("%s: %s: no %s" % (k, p.get("n", ""), "mother" if p.get("f") else "father"))
' "$d" "$F/tree-gaps-checked.txt"; }
# page hygiene (owner 11.12: enforced by the hook, not by instructions): pages-lint.py over every top-level *.html of the site —
# junk phrases from $F/pages-junk.txt (dropped versions, "descendant's guess", research chatter, "to avoid confusion" lists),
# a date stamp on a family-memory label, mutually exclusive versions over 100%, a version at ~5% or less.
# An intentional exception: data-keep="<reason>" on its element. Prints "page:line: rule: snippet"; nothing = clean.
junk_hits() { [ -d "$S" ] || return 0
  python3 -I "$H/pages-lint.py" --junk="$F/pages-junk.txt" --conf="$C" "$S" 2>/dev/null | sed "s#^$S/##"; }
# archive references (shelf marks) whose online status is still unchecked: reports + memories + README (online-pending.py)
online_pending() { python3 -I "$H/online-pending.py" --checked="$F/online-checked.txt" --filed="$F/online-filed.txt" "$F/reports" "$F/memories" "$F/README.md" 2>/dev/null | sed "s#$F/##"; }
