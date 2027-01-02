#!/usr/bin/env bash
# The chronicler's Stop hook: the family pages never fall behind the reports and memories.
# Per branch in pages.conf: the number of ALL "## " headings (any name) and the report hash against .pages-ack/<branch>.
# Plus: new memories in memories/, reports in reports/ not yet in pages.conf.
# Anything unaccepted → blocks the end of the turn once and prints the checklist.
# By hand (daily check): pages-check.sh --print
set -u
. "$(dirname "$0")/lib.sh"
mode=${1:-hook}
if [ "$mode" != --print ]; then
  input=$(cat); echo "$input" | grep -q '"stop_hook_active": *true' && exit 0   # no loops
fi
[ "$mode" = --print ] || "$H/history.sh" commit "autosave $(TZ=$TZN date '+%d.%m %H:%M')" >/dev/null 2>&1 || true
[ -f "$C" ] || { [ "$mode" = --print ] && echo "No $C: run $H/setup.sh"; exit 0; }
if [ "$mode" = --print ]; then app_link; else app_link >/dev/null; fi

msgs=()
while IFS='|' read -r id rep page anchor; do
  [ -n "$id" ] || continue
  r=$(abs "$rep"); [ -f "$r" ] || continue
  read -r n h <<<"$(rstate "$r")"
  read -r an ah <<<"$(cat "$A/$id" 2>/dev/null || echo '0 -')"
  [ "$n $h" = "$an $ah" ] && continue
  if [ "$n" -gt "$an" ]; then
    msgs+=("• $id: $((n-an)) new section(s) → $page and $anchor"$'\n'"$(grep '^## ' "$r" | tail -n $((n-an)) | sed 's/^## /    – /' | cut -c1-120)")
  else
    msgs+=("• $id: report changed (sections were $an, now $n) → check $page and $anchor")
  fi
done < <(branches)

# newer than the last memories ack: compared to the ack file's own mtime (nanoseconds), so a note written in the same
# second just before the ack is not counted again. A note that needs no page (a status question, a living-only lead)
# carries the line "pages: none — <why>" in its first 15 lines and is skipped.
# Subfolders count too (an archive's letter with its scans often gets its own folder; 12.2026: one was missed there).
nm=; while IFS= read -r m; do [ -f "$m" ] || continue
  [ -f "$A/memories" ] && ! [ "$m" -nt "$A/memories" ] && continue
  head -15 "$m" | grep -qiE '^[*_ ]*pages:[*_ ]* *none' && continue
  nm+="${m#"$F"/memories/} "; done < <(find "$F/memories" -name '*.md' 2>/dev/null | sort)
[ -n "$nm" ] && msgs+=("• memories: new/changed memories: $nm(a note that needs no page: add the line \"pages: none — <why>\" to it)")

for r in "$F"/reports/*.md; do
  [ -f "$r" ] || continue
  grep -qF "|${r#$F/}|" "$C" || grep -qF "|$r|" "$C" || msgs+=("• report $(basename "$r") not connected: $H/branch-add.sh <id> \"<Name>\"")
done

# full tree data: every "document" needs a link to the record (shown by the daily check; pages-ack.sh refuses)
nd=$(doc_nolink); [ -n "$nd" ] && [ "$mode" = --print ] && { echo "\"document\" without a link to the record in tree-data.js (add docs, or relabel mem / ver):"; echo "$nd" | sed 's/^/  /'; }

# one parent on the tree, the other missing: shown by the daily check only
tg=$(tree_gaps); [ -n "$tg" ] && [ "$mode" = --print ] && { echo "Only one parent on the full tree (grep the wiki and reports for the child's own records: baptism, marriage, death; named there → add with its label; not named → a line in $F/tree-gaps-checked.txt: \"id | why unknown, which record would tell | date\"):"; echo "$tg" | sed 's/^/  /'; }

# page hygiene (owner 11.12, "I shouldn't have to remind"): dropped versions, research chatter, dated memory labels,
# versions over 100%, ~5% leftovers. Blocks like a finding; pages-ack.sh refuses while any is left.
jh=$(junk_hits); lim=15; [ "$mode" = --print ] && lim=400   # the daily check sees the whole list
[ -n "$jh" ] && msgs+=("• page hygiene: $(printf '%s\n' "$jh" | wc -l) problem(s) on the pages ($S):
$(printf '%s\n' "$jh" | head -$lim | cut -c1-200 | sed 's/^/    /')
  Remove or rewrite each: a dropped or superseded version goes (rewrite to the current one), chatter goes, a memory label has no date,
  versions of one question add up to 100% or less. Keep the family memory and the documents themselves.
  An intentional exception: data-keep=\"<reason>\" on its element. Full list: $H/pages-check.sh --print")

# archive references whose online status nobody checked (owner-tested 12.2026: seven file numbers sat two days as
# "status unknown / digitised?" while the family was told to photograph them in person; one was online and free).
# A report line with such a phrase + a shelf mark like 100/2/345 blocks until the mark is in online-checked.txt
# (result) or online-filed.txt (open research task).
op=$(online_pending)
[ -n "$op" ] && msgs+=("• archive references with unchecked online status: $(printf '%s\n' "$op" | wc -l)
$(printf '%s\n' "$op" | head -15 | cut -c1-180 | sed 's/^/    /')
  Now, free: one research task (the archive's online viewer; its digitised-files list through the box browser; FamilySearch catalogue) → each mark into $F/online-filed.txt as \"mark | task | date\".
  Task closed → $F/online-checked.txt \"mark | online yes/no + link | date\". A letter or an archive visit only after this check.")

# the files relatives download (GEDCOM, wiki archives): behind the tree or the wiki → rebuild. Alone: a short message.
ds=$(downloads_stale)
if [ -n "$ds" ] && [ ${#msgs[@]} -eq 0 ]; then
  reason="The download files are behind the site. Rebuild them now, then end the turn:
$ds"
  if [ "$mode" = --print ]; then echo "$reason"; else jq -n --arg r "$reason" '{decision:"block", reason:$r}'; fi; exit 0
fi
[ -n "$ds" ] && msgs+=("• download files behind the site, rebuild them last:
$(printf '%s\n' "$ds" | sed 's/^/    /')")

if [ ${#msgs[@]} -eq 0 ]; then [ "$mode" = --print ] && echo "All moved."; exit 0; fi

reason="The family pages are behind the findings or need a clean-up. Do not end the turn until you have fixed:
$(printf '%s\n' "${msgs[@]}")
In this same turn, for every finding:
1. Branch page: the person in “Story by generation” and a card under “Details” (full text + source; “Where we searched”: read N of M), “Timeline”, branch tree. REWRITE “In short” whole, never append: Known = the chain of generations, years only (no full dates), 2–3 sentences; Open = what is being searched now and the working version, 1–2 sentences.
2. Old years and labels the finding changed: grep ALL site pages, not only the branch page: grep -n '<old year|name>' $S/*.html $S/tree-data.js (home timeline and “In short”, the tree, other pages). Rewrite every hit.
3. Full tree ($TREE#<branch>): EVERY new person with a label (document / family memory / version). Site with tree-data.js: the person goes into tree-data.js (n, y, s, src, f/m; brothers and sisters into sib; o = the name as the record writes it; src \"doc\" ONLY with docs = a link to the record), the anchor is the tree id or alias; check the file parses. Older site: a box with a who-to-whom caption in $TREE. A finding that must NOT go on the tree (a namesake not proven to be kin, a record about someone already there) → leave the tree alone and say why: --tree-unchanged \"why\" below. Never put a guess on the tree to please this check.
4. Honest labels: the owner's reasoning is “version”/“guess”, never “family memory”. Originals agree on place, names and years and only the surname spelling differs → “document” (note the spelling neutrally). No living people, no owner's name. Old units with ha/km in brackets. A contradiction resolved → rewrite the line.
5. $H/news-add.sh: what was found, where, what it means for the family. “Nothing found” is not news. Old lines in $S/$NEWS the finding contradicts → rewrite (never delete).
6. “updated $(today)” in the header of every changed page.
7. Phone-width screenshot of the branch page and the full tree: look at it.
8. Tree changed → rebuild GEDCOM: $H/gedcom-export.py (tree-data.js or $TREE → $S/$GED; sort out NOT EXPORTED and not found, overrides in $F/itogi/gedcom-popravki.json).
Then: $H/pages-ack.sh <branch|memories> --seen   (tree rightly unchanged: --seen --tree-unchanged \"why\"; nothing to move at all: --nothing \"why\")"

if [ "$mode" = --print ]; then echo "$reason"; exit 0; fi
jq -n --arg r "$reason" '{decision:"block", reason:$r}'
