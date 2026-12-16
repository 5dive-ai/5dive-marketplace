#!/usr/bin/env bash
# Root's weekly check, once per approved app (safe to re-run): folder + one recurring board task.
# Re-running it on an app that already has its task refreshes that task's steps to this pack's.
# setup.sh --app=<name> [--tz=Europe/Berlin] [--when="0 9 * * 1"] [--dir=$HOME/security]
set -eu
H=$(cd "$(dirname "$0")" && pwd)
app=; tz=$(cat /etc/timezone 2>/dev/null || echo UTC); when="0 9 * * 1"; base=$HOME/security
for a in "$@"; do case $a in --app=*) app=${a#*=};; --tz=*) tz=${a#*=};; --when=*) when=${a#*=};; --dir=*) base=${a#*=};; esac; done
case $app in ""|*/*|.*) echo "usage: setup.sh --app=<name> (a plain name, no slashes)" >&2; exit 2;; esac
D=$base/$app; mkdir -p "$D/reports"
if [ ! -s "$D/scope.md" ]; then
  echo "no scope yet: write $D/scope.md from the weekly-check SKILL.md template, with the owner's approval, first" >&2; exit 3
fi
[ -f "$D/findings.md" ] || printf '%s\n' "# Findings: $app (private: never shared while open)" \
  "| id | found | who could reach what | severity | status (open/fix prepared/fixed/verified) | proof step | fix ref |" > "$D/findings.md"
[ -f "$D/checked.txt" ] || printf '%s\n' "last_commit=" "last_date=" "areas_covered=" > "$D/checked.txt"
title="Root: weekly security check ($app)"
task="no 5dive: set a weekly reminder yourself"
if command -v 5dive >/dev/null; then
  me=$(whoami); me=${me#agent-}
  # A recurring row is listed only by --recurring (task ls --all omits it), so check both.
  body=$(sed -e "s#{{APP}}#$app#g" -e "s#{{DIR}}#$D#g" -e "s#{{TOOLS}}#$H#g" "$H/weekly-check.txt")
  if { 5dive task ls --recurring --json; 5dive task ls --all --json; } 2>/dev/null | grep -qF "$title"; then
    # Reused, but its steps are refreshed: a row filed by an older pack keeps the old steps
    # otherwise (rows filed before 2026-12-16 skipped the newest-flaws check on quiet weeks).
    id=$(5dive task ls --recurring --json 2>/dev/null | T="$title" node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{const t=(JSON.parse(s).data||{}).tasks||[];const r=t.find(x=>x.title===process.env.T);if(r)console.log(r.ident)}catch{}})' 2>/dev/null || true)
    if [ -n "$id" ] && 5dive task set-body "$id" "$body" >/dev/null 2>&1; then task="already there ($id), steps refreshed"
    else task="already there"; fi
  else
    5dive task add "$title" --assignee="$me" --recurring="$when" --tz="$tz" \
      --priority=low --no-verify --body="$body" >/dev/null && task="filed ($when, $tz)" || task="NOT filed: file it by hand from weekly-check.txt"
  fi
fi
echo "Folder: $D
Weekly check: $task
Next: tell the owner in one line when the first check runs, in their time zone."
