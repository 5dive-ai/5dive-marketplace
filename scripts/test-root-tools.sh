#!/usr/bin/env bash
# Root's own tools, on a made-up server (DIVE-11423). No network: `5dive` and `curl` are fakes.
#   R1  recheck --fixed refuses text the sweep never listed (a whole report line, a typo),
#       exits 2, prints the closest id and records nothing.
#   R2  --fixed refuses a fix that did not take; accepts one that did.
#   R3  a recorded fix that is undone is reported, with a sweep no older than 5 minutes.
#   R4  an old record holding the whole report line is matched to its id and reported.
#   R5  an old record that is no id at all is named for a day, then not again.
#   R6  a fix can be recorded after a later sweep no longer lists it.
#   B1  root's view running out of time (DIVE-11637): --ids exits 3 and says so, also from the
#       kept sweep and on a server that never had the view; the report still gets written.
#   B2  recheck.sh and --fixed then say they could not run, and record nothing.
#   B3  the view refused: exit 3 only where an earlier sweep had it; an older 5dive stays exit 0.
#   B4  the view back: exit 0 again, the same ids as before.
#   W1  the watch (DIVE-11759): open, still open, closed, reopened: a sign on the first and last only.
#   W2  a source that failed changes nothing: no sign when it answers again.
#   W3  back within quiet=: no sign yet, one when quiet ends if it is still open; many at once too.
#   W4  again= : off for other signals, on when asked, refused with act= or on another kind.
#   W5  the real sweep: a view that did not answer keeps its last findings, so no false sign.
#   W6  the task could not be filed once (DIVE-11790): exactly one task, on the next pass, for one
#       item, seven at once, one of two, a deploy and a library flaw; the hourly cap still drops.
#   W7  the same with act=: the retry names the first block and never blocks again (an Undo holds).
#   W8  a source that fails once (DIVE-12218): asked again in the same pass, no sign, the error text in
#       signs.log, a new item still signed; a flaw check that found flaws is not run twice.
#   W9  a source that keeps failing: a sign at once, none within the hour, one again after it; the error
#       text is in signs.log and never in the task.
#   W10 six broken sources take at most 3 of the 6 tasks an hour, so a real sign is still filed.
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
  "guard look posture --json") [ ! -e "$FAKE/slow" ] || exec sleep 20; [ ! -e "$FAKE/denied" ] || exit 4
     jq -cn --slurpfile i "$FAKE/items" '{ok:true,data:{items:$i,checked:[],not_checked:[]}}' ;;
  "guard look ports --json") [ ! -e "$FAKE/once" ] || { rm "$FAKE/once"; echo '{"ok":false,"error":{"message":"guard-busy"}}'; exit 1; }
     cat "$FAKE/ports" ;;
  "guard block "*) echo "$*" >> "$FAKE/blocks"; echo '{"ok":true,"data":{"id":7}}' ;;
  "task add "*) [ ! -e "$FAKE/noadd" ] || exit 1
     [ ! -e "$FAKE/noadd2" ] || [[ $3 != *"new: b"* ]] || exit 1
     printf '%s\n' "$*" >> "$FAKE/added"; echo '{"ok":true,"data":{"ident":"T-1"}}' ;;
  "agent send "*) ;;
  "guard look web --json") [ ! -e "$FAKE/noweb" ] || exit 1
     [ ! -e "$FAKE/leaky" ] || { echo '{"ok":true,"data":{"leaks":[{"host":"box.example.com","path":"/.env","sources":1,"count":1,"status":200}],"sources":[],"requests":1,"not_checked":[]}}'; exit 0; }
     jq -cn '{ok:true,data:{leaks:[],sources:[],requests:0,hosts:[{host:"box.example.com"}],routes:["https://Hand.Example.com/Made/"],not_checked:[]}}' ;;
  "guard look skills --json") [ ! -e "$FAKE/noskills" ] || exit 1
     [ ! -e "$FAKE/leaky" ] || { echo '{"ok":true,"data":{"items":[{"sev":"high","check":"skill-pipe-shell","where":"dev/x:pipe:example.com","who":"w","why":"y","fix":"f","rebreak":""}],"checked":[],"not_checked":[]}}'; exit 0; }
     echo '{"ok":true,"data":{"items":[],"checked":[],"not_checked":[]}}' ;;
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

P=$HOME/security/posture; export POSTURE_ROOT_WAIT=1
sweep() { "$TOOLS/posture.sh" "$@" > "$T/sout" 2> "$T/serr"; echo $?; }
hole; b0=$(sweep --ids --no-probe); i0=$(cat "$T/sout"); touch "$FAKE/slow"
b1=$(sweep --ids --no-probe); e1=$(cat "$T/serr"); b1k=$(sweep --ids --max-age=600); b1r=$(sweep --no-probe); n1=$(cat "$T/sout")
printf '2026-12-23T10:46:04Z\t%s\n' "$ID" > "$FX"; b2=$(rc); e2=$(cat "$T/err"); b2f=$(rc --fixed "$ID"); e2f=$(cat "$T/err"); n2=$(cat "$FX")
rm -f "$P/root-view-seen" "$P/latest.json"; b1n=$(sweep --ids --no-probe)
check "B1 out of time: --ids exits 3 and says why, also from the kept sweep and on a first sweep; the report is written and says it" \
  '[ "$b1$b1k$b1n$b1r" = 3330 ] && grep -q "ran out of time after 1 s" <<< "$e1" && grep -q "ran out of time after 1 s" <<< "$n1" && ! grep -q "older than" <<< "$n1"' "$b1 $b1k $b1n $b1r / $e1"
check "B2 recheck.sh and --fixed say the sweep could not run, exit 3 and record nothing" \
  '[ "$b2$b2f" = 33 ] && grep -q "could not run the sweep" <<< "$e2" && grep -q "could not run the sweep" <<< "$e2f" && [ "$n2" = "2026-12-23T10:46:04Z	$ID" ]' "$b2 $b2f / $e2 / $e2f"
rm -f "$FAKE/slow" "$P/latest.json"; touch "$FAKE/denied"; b3=$(sweep --ids --no-probe); b3o=$(sweep --no-probe); n3=$(cat "$T/sout")
printf '{"items":[],"checked":["control: an ordinary account reads /etc/passwd and not /etc/shadow: ok"],"not_checked":[]}' > "$P/latest.json"
b3h=$(sweep --ids --no-probe); e3=$(cat "$T/serr")
check "B3 refused: exit 3 where an earlier sweep had the view (read from the old latest.json too), exit 0 where none did" \
  '[ "$b3$b3o$b3h" = 003 ] && grep -q "older than the view" <<< "$n3" && grep -q "failed with exit code 4" <<< "$e3"' "$b3 $b3o $b3h / $e3"
rm -f "$FAKE/denied"; b4=$(sweep --ids --no-probe)
check "B4 the view back: exit 0 and the same ids, nothing on stderr" '[ "$b0$b4" = 00 ] && [ "$i0" = "$(cat "$T/sout")" ] && [ "$i0" = "$ID" ] && [ ! -s "$T/serr" ]' "$b0 $b4 $i0"
unset POSTURE_ROOT_WAIT; rm -f "$FX"

WT=${ROOT_WATCH:-$HERE/../packs/root/skills/watch/tools}/watch.sh; export WATCH_DIR=$T/w WATCH_RETRY=0; mkdir -p "$WATCH_DIR"
W0=1800000000; I=$T/witems; SL=$WATCH_DIR/signs.log
conf() { rm -rf "$WATCH_DIR/state" "$SL"; printf '%s\n' "$@" > "$WATCH_DIR/watch.conf"; : > "$I"; wpass 0; }
wpass() { WATCH_NOW=$((W0 + $1)) bash "$WT" > /dev/null 2> "$T/werr"; }
at() { wpass "$1"; grep -cE ' (TASK|LOG-ONLY) ' "$SL"; }                       # signs so far
SRC="cmd:[ ! -e $T/wfail ] && cat $I"
conf "new posture live every=60 $SRC"
echo "$ID" > "$I"; w1=$(at 3600); w1+=$(at 7200); : > "$I"; w1+=$(at 10800); echo "$ID" > "$I"; w1+=$(at 14400); w1+=$(at 18000)
check "W1 open, still open, closed, reopened, still open: signs on the first and the reopening only" \
  '[ "$w1" = 11122 ] && [ "$(grep -c " TASK .*$ID" "$SL")" = 2 ]' "$w1 / $(cat "$SL" "$T/werr")"
b=$(cat "$WATCH_DIR/state/posture.base"); touch "$T/wfail"; wpass 21600; bf=$(cat "$WATCH_DIR/state/posture.base"); rm -f "$T/wfail"
wpass 25200
check "W2 a failed read is said, keeps the base and raises nothing when the source answers again" \
  '[ -n "$b" ] && [ "$b" = "$bf" ] && [ "$(grep -c "TASK .*$ID" "$SL")" = 2 ] && grep -q "could not check: source failed" "$SL"' "$b / $bf / $(cat "$SL")"
conf "new rebroken every=60 $SRC"
echo a > "$I"; w3=$(at 60); : > "$I"; w3+=$(at 120); echo a > "$I"; w3+=$(at 180); w3+=$(at 3720); w3+=$(at 3780)
conf "new rebroken every=60 $SRC"
seq 7 > "$I"; w3m=$(at 60); : > "$I"; w3m+=$(at 120); seq 7 > "$I"; w3m+=$(at 180); w3m+=$(at 3720); w3m+=$(at 3780)
check "W3 back within the quiet hour: one sign when it ends, not none and not two; seven at once the same" \
  '[ "$w3" = 11122 ] && [ "$w3m" = 11122 ]' "$w3 $w3m / $(cat "$SL")"
flap() { conf "$1"; echo a > "$I"; at 3600; : > "$I"; at 7200; echo a > "$I"; at 10800; }
w4=$(flap "new ports every=60 $SRC" | paste -sd ''); w4y=$(flap "new ports again=yes every=60 $SRC" | paste -sd ''); w4n=$(flap "new posture again=no every=60 $SRC" | paste -sd '')
printf '%s\n' "new keys again=yes act=block-key guard:keys" "rate r again=yes guard:auth-fails" "new x again=maybe $SRC" > "$WATCH_DIR/watch.conf"
w4c=$(bash "$WT" --check 2>&1)
check "W4 again= is off for other signals, on when asked, off when told, refused with act=, on a rate and with another value" \
  '[ "$w4 $w4y $w4n" = "111 112 111" ] && [ "$(grep -c "^BAD line .*again" <<< "$w4c")" = 3 ]' "$w4 $w4y $w4n / $w4c"
closed; rm -f "$P/latest.json"; conf "new posture live every=60 cmd:$TOOLS/posture.sh --ids --no-probe"
touch "$FAKE/leaky"; w5=$(at 3600); touch "$FAKE/noweb" "$FAKE/noskills"; w5+=$(at 7200); w5o=$("$TOOLS/posture.sh" --no-probe)
rm -f "$FAKE/noweb" "$FAKE/noskills"; w5+=$(at 10800); rm -f "$FAKE/leaky"; w5+=$(at 14400); touch "$FAKE/leaky"; w5+=$(at 18000); rm -f "$FAKE/leaky"
check "W5 a sweep whose web and skills views did not answer keeps their findings and says so; a real close and reopen is signed" \
  '[ "$w5" = 22224 ] && [ "$(grep -c "are from an earlier sweep" <<< "$w5o")" = 2 ]' "$w5 / $(cat "$SL") / $w5o"
tasks() { wpass "$1"; grep -c ' TASK ' "$SL"; }
once() { touch "$FAKE/noadd"; w6=$(tasks 3600); rm -f "$FAKE/noadd"; w6+=$(tasks 3660)$(tasks 3720)$(tasks 7500); }   # filing fails once, then works
w6a=; for n in ports posture; do for c in 1 7; do conf "new $n live every=60 $SRC"; seq "$c" > "$I"; once; w6a+="$w6 "; done; done
conf "new ports live every=60 $SRC"; printf 'a\nb\n' > "$I"; touch "$FAKE/noadd2"; w6b=$(tasks 3600); rm -f "$FAKE/noadd2"; w6b+=$(tasks 3660)$(tasks 3720)
w6b+=$(grep -c 'TASK .*new: b' "$SL")
G=$T/repo; git init -q "$G"; gc() { git -C "$G" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m "$1"; }
gc one; conf "deploy app live every=60 git:$G"; gc two; once; w6d=$w6
conf "flaw deps live every=60 $SRC"; echo CVE-2026-12345 > "$I"; once; w6f=$w6
conf "new ports live every=60 $SRC"; for i in 1 2 3 4 5 6 7 8; do seq "$i" > "$I"; wpass $((3600 + i * 60)); done; w6c=$(tasks 9000)$(grep -c ' CAPPED ' "$SL")
check "W6 filing fails once: exactly one task on the next pass, for one item, seven, one of two, a deploy and a flaw; the cap still drops" \
  '[ "$w6a" = "0111 0111 0111 0111 " ] && [ "$w6b" = 1221 ] && [ "$w6d" = 0111 ] && [ "$w6f" = 0111 ] && [ "$w6c" = 62 ]' "$w6a/ $w6b / $w6d / $w6f / $w6c / $(cat "$SL" "$T/werr")"
: > "$FAKE/ports"; : > "$FAKE/added"; conf "new ports live act=block-port every=60 guard:ports"
echo '{"ok":true,"data":{"items":[{"port":4444,"proto":"tcp","process":"x"}]}}' > "$FAKE/ports"; once
check "W7 act= and filing fails once: one block, and the one task names it" \
  '[ "$w6" = 0111 ] && [ "$(wc -l < "$FAKE/blocks")" = 1 ] && [ "$(grep -c "already blocked port 4444/tcp (block 7" "$FAKE/added")" = 1 ] && [ ! -s "$WATCH_DIR/state/acted" ]' \
  "$w6 / $(cat "$FAKE/blocks" "$SL" "$T/werr")"
ONCE="cmd:[ ! -e $T/wonce ] || { rm $T/wonce; echo half; echo cmd-busy >&2; exit 1; }; cat $I"
conf "new ports live every=60 guard:ports" "new disk live every=60 $ONCE"; echo a > "$I"; touch "$FAKE/once" "$T/wonce"
echo '{"ok":true,"data":{"items":[{"port":5555,"proto":"tcp"}]}}' > "$FAKE/ports"; w8=$(tasks 3600)$(grep -c 'could not check' "$SL")$(grep -c half "$SL")
w8+=$(grep -cE ' RETRY (ports: .*guard-busy|disk: .*cmd-busy)' "$SL")
: > "$T/runs"; conf "flaw deps live every=60 cmd:echo x >> $T/runs; echo CVE-2026-1111; exit 1"; w8+=$(wc -l < "$T/runs")
check "W8 a source that fails once is asked again at once: no could-not-check sign, the new items signed, the error text kept; flaws found is no failure" \
  '[ "$w8" = 20021 ]' "$w8 / $(cat "$SL" "$T/werr")"
: > "$FAKE/added"; conf "new disk live every=60 cmd:echo tok-123 >&2; exit 7"; w9=$(tasks 0)$(tasks 60)$(tasks 3540)$(tasks 3600)$(tasks 3660)$(tasks 7200)
check "W9 a source that keeps failing: one sign, quiet for the hour, then one each hour; the error text only in signs.log" \
  '[ "$w9" = 111223 ] && [ "$(grep -c "ERROR disk: tok-123 (exit 7)" "$SL")" = 3 ] && ! grep -q tok-123 <(grep -v "^Signal: " "$FAKE/added" | sed "s/source failed: cmd:.*//")' "$w9 / $(cat "$SL" "$FAKE/added" "$T/werr")"
conf "new a live every=60 cmd:false" "new b live every=60 cmd:false" "new c live every=60 cmd:false" "new d live every=60 cmd:false" \
  "new e live every=60 cmd:false" "new f live every=60 cmd:false" "new ports live every=60 $SRC"
echo x > "$I"; w10=$(tasks 3600)$(tasks 3660)$(grep -c 'TASK .*new: x' "$SL")
check "W10 six broken sources leave room for a real sign, also an hour later" '[ "$w10" = 771 ]' "$w10 / $(cat "$SL")"
unset WATCH_DIR WATCH_RETRY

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
