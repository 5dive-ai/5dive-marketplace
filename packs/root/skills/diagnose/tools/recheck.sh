#!/usr/bin/env bash
# Does a fix survive? A fix that a tool, a deploy or a cron job quietly undoes is
# the miss an expert does not make (a route change once reset a Caddyfile to 0644).
#
# recheck.sh --fixed "<check> <where>"   record a fix you just applied. It re-runs the
#                                        sweep NOW and exits 1 if the finding is still
#                                        there (not fixed: say so, do not record it).
# recheck.sh                             one "rebroken <check> <where> (fixed <date>)"
#                                        line per recorded fix that is back. The watch
#                                        runs this every 30 minutes (a new line is a sign).
# recheck.sh --list                      the recorded fixes
# The id is a line of `posture.sh --ids`: copy it from there.
set -u
H=$(cd "$(dirname "$0")" && pwd)
D=$HOME/security/posture; mkdir -p "$D"; F=$D/fixed.tsv; touch "$F"; chmod 600 "$F"
case "${1:-}" in
  --fixed)
    id=${2:?usage: recheck.sh --fixed \"<check> <where>\" (a line of posture.sh --ids)}
    if "$H/posture.sh" --ids | grep -qxF -- "$id"; then
      echo "still there: $id. Not recorded: the fix did not take (check it at the source)." >&2; exit 1
    fi
    printf '%s\t%s\n' "$(date -u +%FT%TZ)" "$id" >> "$F"
    echo "fixed and verified now: $id. The watch re-checks it every 30 minutes and tells you if it comes back." ;;
  --list) cat "$F" ;;
  "")
    [ -s "$F" ] || exit 0
    now=$("$H/posture.sh" --ids --max-age=1800) || { echo "could not run the sweep" >&2; exit 3; }
    while IFS=$'\t' read -r when id; do
      [ -n "$id" ] && printf '%s\n' "$now" | grep -qxF -- "$id" && echo "rebroken $id (fixed $when)"
    done < "$F"; exit 0 ;;
  *) sed -n '2,13p' "$0"; exit 2 ;;
esac
