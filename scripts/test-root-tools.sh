#!/usr/bin/env bash
# Root's own tools, on a made-up server (DIVE-11423). No network: `5dive` and `curl` are fakes.
#   R1  recheck --fixed refuses text the sweep never listed (a whole report line, a typo),
#       exits 2, prints the closest id and records nothing.
#   R2  --fixed refuses a fix that did not take; accepts one that did.
#   R3  a recorded fix that is undone is reported, with a sweep no older than 5 minutes.
#   R4  an old record holding the whole report line is matched to its id and reported.
#   R5  an old record that is no id at all is named for a day, then not again.
#   R6  a fix can be recorded after a later sweep no longer lists it.
#   L1  the leak probe asks a site published under a path, there and not only at the top.
#   L2  a page that answers 200 to everything is not a leak.
#   O1  the trading order scripts refuse what is above the owner's limits (their own test file).
#   L3  a published address only root's view knows is asked too; the host is lower-cased, the path is not.
# shellcheck disable=SC2016,SC2034
set -u
HERE=$(cd "$(dirname "$0")" && pwd); TOOLS=${ROOT_TOOLS:-$HERE/../packs/root/skills/diagnose/tools}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME=$T/home FAKE=$T/fake; mkdir -p "$HOME" "$FAKE/bin"; export PATH=$FAKE/bin:$PATH
pass=0; fail=0
check() { if eval "$2"; then pass=$((pass + 1)); echo "ok   - $1"; else fail=$((fail + 1)); echo "FAIL - $1"; echo "   ${3:-}"; fi; }

cat > "$FAKE/bin/5dive" <<'F'
#!/usr/bin/env bash
case "$*" in
  "guard look posture --json") jq -cn --slurpfile i "$FAKE/items" '{ok:true,data:{items:$i,checked:[],not_checked:[]}}' ;;
  "guard look web --json") jq -cn '{ok:true,data:{leaks:[],sources:[],requests:0,hosts:[{host:"box.example.com"}],routes:["https://Hand.Example.com/Made/"],not_checked:[]}}' ;;
  "guard look skills --json") echo '{"ok":true,"data":{"items":[],"checked":[],"not_checked":[]}}' ;;
  "route ls --json") echo '{"ok":true,"data":{"routes":[{"name":"/shop","port":8088,"url":"https://box.example.com/shop/","private":false}]}}' ;;
  *) exit 1 ;;
esac
F
cat > "$FAKE/bin/curl" <<'F'
#!/usr/bin/env bash
out=-; prev=; for a in "$@"; do [ "$prev" = -o ] && out=$a; prev=$a; url=$a; done
echo "$url" >> "$FAKE/asked"
body="not here"; code=404
case "$url" in
  https://box.example.com/shop/.htaccess) body="RewriteEngine On"; code=200 ;;
  "https://box.example.com/shop/?rest_route=/wp/v2/users") body='[{"slug":"marta"}]'; code=200 ;;
  https://box.example.com/shop/*) ;;
  https://box.example.com/*) body='RewriteEngine DB_PASSWORD "slug": '; code=200 ;;
esac
if [ "$out" = - ]; then printf '%s\n%s' "$body" "$code"; else printf '%s' "$body" > "$out"; printf '%s' "$code"; fi
F
# the seat's own file search has nothing to say on a made-up server
printf '#!/bin/sh\nexit 0\n' > "$FAKE/bin/find"
chmod +x "$FAKE/bin/"*
hole() { jq -cn '{sev:"high",check:"secret-file",where:"/srv/shop/.env lines 3 (mode 644 root:root)",who:"w",why:"y",fix:"f",rebreak:"r"}' > "$FAKE/items"; }
closed() { : > "$FAKE/items"; }
aged() { touch -d "-$1 seconds" "$HOME/security/posture/latest.json"; }
rc() { "$TOOLS/recheck.sh" "$@" > "$T/out" 2> "$T/err"; echo $?; }
FX=$HOME/security/posture/fixed.tsv; ID="secret-file /srv/shop/.env"

hole; "$TOOLS/posture.sh" > /dev/null
closed
LONG="$ID lines 3 (mode 644 root:root)"
r1=$(rc --fixed "$LONG"); e1=$(cat "$T/err"); r1b=$(rc --fixed "secret-file /srv/shp/.env"); e1b=$(cat "$T/err")
check "R1 text the sweep never listed is refused, the closest id is printed, nothing is recorded" \
  '[ "$r1" = 2 ] && [ "$r1b" = 2 ] && [ ! -s "$FX" ] && grep -qxF "  $ID" <<< "$e1" && grep -qxF "  $ID" <<< "$e1b"' "$r1 $r1b $e1"
: > "$FX"
hole; r2=$(rc --fixed "$ID"); n2=$(wc -l < "$FX"); closed; "$TOOLS/posture.sh" > /dev/null; r2b=$(rc --fixed "$ID")
check "R2 and R6: still there is refused; closed is recorded, also after a later sweep dropped it" \
  '[ "$r2" = 1 ] && [ "$n2" = 0 ] && [ "$r2b" = 0 ] && [ "$(cut -f2 "$FX")" = "$ID" ]' "$r2 $n2 $r2b $(cat "$T/err")"
rc > /dev/null; q=$(cat "$T/out"); hole; aged 600; rc > /dev/null
check "R3 silent while it holds; an undone fix is reported though the last sweep is only 10 minutes old" \
  '[ -z "$q" ] && grep -q "^rebroken $ID (fixed " "$T/out"' "$q / $(cat "$T/out")"
printf '2026-12-23T10:46:04Z\t%s\n' "$LONG" > "$FX"; rc > /dev/null
check "R4 an old record with the whole report line is matched to its id" 'grep -qxF "rebroken $ID (fixed 2026-12-23T10:46:04Z)" "$T/out"' "$(cat "$T/out")"
printf '2026-12-23T10:46:04Z\tthe shop thing\n' > "$FX"; rc > /dev/null; a=$(cat "$T/out")
[ -f "$HOME/security/posture/unmatched-said" ] && sed -i "s/^[0-9]*/$(( $(date +%s) - 90000 ))/" "$HOME/security/posture/unmatched-said"
rc > /dev/null
check "R5 a record that is no id is named, then not again after a day" '[[ $a == "never-rechecked the shop thing"* ]] && [ ! -s "$T/out" ]' "$a / $(cat "$T/out")"

L=$("$TOOLS/leakprobe.sh" --lines)
check "L1 the site under /shop is asked, and what it leaks is named" \
  'grep -q "^leak https://box.example.com/shop/.htaccess " <<< "$L" && grep -qF "leak https://box.example.com/shop/?rest_route=/wp/v2/users " <<< "$L"' "$L"
check "L2 a page that answers 200 to everything is no leak" '! grep -q "example.com/[.?w]" <<< "$L"' "$L"
check "L3 an address only the root view knows is asked" 'grep -qxF "https://hand.example.com/Made/.env" "$FAKE/asked"' "$(grep -i hand "$FAKE/asked" | head -3)"

O=$(python3 "$HERE/../packs/root/skills/trading-scripts/tools/test_order_scripts.py" 2>&1); o=$?
check "O1 the order scripts: every limit holds on recorded data and on fake brokers (DIVE-11594)" '[ "$o" = 0 ]' "$O"
P=packs/root   # DIVE-11518: Root told an owner with no Telegram to tap buttons nobody had sent
miss=   # every file that lacks it, so one good file cannot hide a bad one
for f in CLAUDE.md manifest.json skills/diagnose/SKILL.md skills/watch/SKILL.md; do grep -q "NO BUTTON" "$P/$f" || miss+=" $f"; done
check "T1 every text that offers a fix says what to do when the answer is NO BUTTON" \
  '[ -z "$miss" ]' "missing in:$miss"

echo "PASS=$pass FAIL=$fail"; [ "$fail" = 0 ]
