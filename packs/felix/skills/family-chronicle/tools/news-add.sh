#!/usr/bin/env bash
# A line in "What's new" (top of news.json). Same turn as the finding.
# news-add.sh <branch> <link> <title> <label> <text>
#   branch: id from pages.conf; label: one of labels= in pages.conf (document | family memory | version · ~N% | guess),
#   written in the site's language; text: what was found, where, and what it means for the family, in plain words.
# Refused: "nothing found" (report only), names of the living (living.txt), text with no meaning (under 60 characters).
# The template's invented example lines ("demo": true) are dropped with the first real line.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
[ $# -eq 5 ] || { sed -n '2,7p' "$0"; exit 2; }
b=$1; h=$2; t=$3; g=$4; x=$5
branches | cut -d'|' -f1 | grep -qx "$b" || { echo "REFUSED: no branch \"$b\" in $C"; exit 2; }
# labels: pages.conf labels=<document>|<family memory>|<version>|<guess> in the site's language; without it, English and Russian
L=$(cget labels); L=${L:-document|family memory|version|guess|документ|со слов семьи|версия|догадка}
V=$(cut -d'|' -f3 <<<"$L|||")
ok=; IFS='|' read -ra LS <<<"$L"; for l in "${LS[@]}"; do [ -n "$l" ] && [ "$g" = "$l" ] && ok=1; done
[ -n "$V" ] && [[ "$g" == "$V · ~"*"%" && "${g#"$V · ~"}" =~ ^[0-9]+%$ ]] && ok=1
[[ "$g" =~ ^version\ ·\ ~[0-9]+%$|^версия\ ·\ ~[0-9]+%$ ]] && [ -z "$(cget labels)" ] && ok=1
[ -n "$ok" ] || { echo "REFUSED: label must be one of: ${L//|/ | } (version may carry \" · ~N%\")"; exit 2; }
NF='ничего не (нашли|найдено|нашлось)|не наш(ли|ёл|лось)|не найден(о|а|ы)?([^[:alpha:]]|$)|нет записей|безрезультат|nothing (was )?found|found nothing|not found|no (records|results|matches)'
X=$(cget nothing_found); [ -n "$X" ] && NF="$NF|$X"      # pages.conf nothing_found=<the same phrases in the site's language>
if grep -qiE "$NF" <<<"$t $x"; then echo "REFUSED: \"nothing found\" is not news. Report only."; exit 2; fi
[ ${#x} -ge 60 ] || { echo "REFUSED: say what it means for the family (not a bare document)"; exit 2; }
tmpc=$(mktemp); printf '%s\n%s\n' "$t" "$x" > "$tmpc"; hits=$(living_hits "$tmpc"); rm -f "$tmpc"
[ -z "$hits" ] || { echo "REFUSED: name of a living person (living.txt). Write \"a descendant\", \"a grandson\"."; exit 2; }
N=$S/$NEWS; [ -f "$N" ] || echo '[]' > "$N"
mkdir -p "$F/.backup"; cp "$N" "$F/.backup/news-$(date -u +%Y%m%dT%H%M%S).json"
d=$(today); tmp=$(mktemp)
jq --arg d "$d" --arg b "$b" --arg h "$h" --arg t "$t" --arg g "$g" --arg x "$x" \
  '[{date:$d,branch:$b,href:$h,title:$t,text:$x,tag:$g}] + [.[] | select(.demo != true)]' "$N" > "$tmp"
jq -e 'type=="array" and length>0' "$tmp" >/dev/null
cat "$tmp" > "$N"; rm -f "$tmp"                      # same file: owner and permissions unchanged
echo "OK: line added ($d, $b)"
"$H/history.sh" commit "news: $t" >/dev/null 2>&1 || true
k=$(grep -oiE '(пра)*(дед|бабушк|бабк|внук|внучк|дяд|тёт|тет|племянни|кузен|двоюродн|сват|свёкр|тёщ|зят|невестк)[[:alpha:]]*|((great-)*grand)?(father|mother|son|daughter|parent)s?|uncles?|aunts?|cousins?|nephews?|nieces?|[a-z]+-in-law' <<<"$t $x" | sort -u | tr '\n' ' ' || true)
[ -n "$k" ] && echo "Re-read who is who to whom (counting generations from whom?): $k"
echo "Remember to set \"updated $d\" in the branch page header."
[ -n "$URL" ] && echo "news.json: $(curl -s -o /dev/null -w '%{http_code}' "$URL$NEWS")" || true
