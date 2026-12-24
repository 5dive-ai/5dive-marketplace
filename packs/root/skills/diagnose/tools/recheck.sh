#!/usr/bin/env bash
# Does a fix survive? A fix that a tool, a deploy or a cron job quietly undoes is
# the miss an expert does not make (a route change once reset a Caddyfile to 0644).
#
# recheck.sh --fixed "<check> <where>"   record a fix that was just applied. The id must
#                                        be one the sweep listed before the fix (a line of
#                                        `posture.sh --ids`): any other text exits 2 with the
#                                        closest ids, because it could never be seen to come
#                                        back. Then it re-runs the sweep NOW and exits 1 if
#                                        the finding is still there (not fixed: say so).
# recheck.sh                             one "rebroken <check> <where> (fixed <date>)"
#                                        line per recorded fix that is back. The watch
#                                        runs this every 30 minutes (a new line is a sign).
#                                        A record that is no id is named for one day.
# recheck.sh --list                      the recorded fixes
set -u
H=$(cd "$(dirname "$0")" && pwd)
D=$HOME/security/posture; mkdir -p "$D"; F=$D/fixed.tsv; touch "$F"; chmod 600 "$F"
SEEN=$D/seen-ids      # every id a sweep has listed; posture.sh adds to it
SAID=$D/unmatched-said
# a server swept before seen-ids existed: start it from the last sweep
[ -e "$SEEN" ] || "$H/posture.sh" --seen-ids >/dev/null 2>&1

closest() { # text -> up to 5 ids: the ones it starts with or that start with it, then the same check
  { awk -v t="$1" 'index(t, $0) == 1 || index($0, t) == 1' "$SEEN"
    awk -v c="${1%% *}" '$1 == c' "$SEEN"; } 2>/dev/null | awk '!d[$0]++' | head -n 5
}
id_in() { # a recorded text -> the id it is, or the longest id it starts with (a whole report line)
  awk -v t="$1" '(t == $0 || index(t, $0 " ") == 1) && length($0) > length(b) { b = $0 } END { if (b == "") exit 1; print b }' "$SEEN" 2>/dev/null
}
case "${1:-}" in
  --fixed)
    id=${2:?usage: recheck.sh --fixed \"<check> <where>\" (a line of posture.sh --ids)}
    if ! grep -qxF -- "$id" "$SEEN" 2>/dev/null; then
      { echo "not recorded: the sweep never listed \"$id\", so it could never tell you that this came back."
        c=$(closest "$id"); if [ -n "$c" ]; then echo "Closest ids:"; printf '%s\n' "$c" | sed 's/^/  /'; else echo "The ids are the lines of: posture.sh --ids"; fi; } >&2
      exit 2
    fi
    now=$("$H/posture.sh" --ids --fresh) || { echo "could not run the sweep, so the fix is not recorded" >&2; exit 3; }
    if grep -qxF -- "$id" <<< "$now"; then
      echo "still there: $id. Not recorded: the fix did not take (check it at the source)." >&2; exit 1
    fi
    awk -F'\t' -v id="$id" '$2 != id' "$F" > "$F.t"; printf '%s\t%s\n' "$(date -u +%FT%TZ)" "$id" >> "$F.t"
    chmod 600 "$F.t"; mv -f "$F.t" "$F"
    echo "fixed and verified now: $id. The watch re-checks it every 30 minutes and tells you if it comes back." ;;
  --list) cat "$F" ;;
  "")
    [ -s "$F" ] || exit 0
    # young: a sweep from half an hour ago would show a fix undone since as still holding
    now=$("$H/posture.sh" --ids --max-age=300) || { echo "could not run the sweep" >&2; exit 3; }
    t=$(date +%s)
    while IFS=$'\t' read -r when text; do
      [ -n "$text" ] || continue
      if id=$(id_in "$text"); then
        grep -qxF -- "$id" <<< "$now" && echo "rebroken $id (fixed $when)"
      else
        said=$(awk -F'\t' -v x="$text" '$2 == x { print $1; exit }' "$SAID" 2>/dev/null)
        [ -n "$said" ] || { said=$t; printf '%s\t%s\n' "$t" "$text" >> "$SAID"; }
        [ $((t - said)) -lt 86400 ] && echo "never-rechecked $text (recorded $when): not an id of the sweep, so nobody would notice it coming back. Look at it now and record it again with an id of posture.sh --ids"
      fi
    done < "$F"; exit 0 ;;
  *) sed -n '2,17p' "$0"; exit 2 ;;
esac
