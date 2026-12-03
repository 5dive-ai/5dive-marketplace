#!/usr/bin/env bash
# Version history: the family folder (wiki, memories, reports, README) and the site, two git stores
# in $F/.history/, OUTSIDE the site folder (a .git folder on the site would leak the whole history by URL, erased living names included).
#   history.sh init                 once (setup.sh calls it)
#   history.sh commit "<what>"      save if anything changed (news-add, pages-ack and the Stop hook call it)
#   history.sh log [<path>]         what changed and when
#   history.sh restore <hash> <path> put a file back to a version (path from the family or site folder)
set -u
. "$(dirname "$0")/lib.sh"
HD=$F/.history
g() { local r=$1; shift; git --git-dir="$HD/$r.git" -c user.name=letopisets -c user.email=letopisets@localhost "$@"; }
repo_of() { case $(cd "$(dirname "$1")" 2>/dev/null && pwd)/ in "$S"/*) echo site;; *) echo family;; esac; }
case ${1:-} in
init)
  command -v git >/dev/null || { echo "no git: history not enabled"; exit 0; }
  mkdir -p "$HD"
  for r in family site; do
    [ -d "$HD/$r.git" ] && continue
    wt=$F; [ $r = site ] && wt=$S
    git init -q --bare "$HD/$r.git"; g $r config core.bare false; g $r config core.worktree "$wt"
    printf '%s\n' '.history/' '.backup/' '.pages-ack/' '.living.tmp' '*.bak*' '*.zip' '__pycache__/' > "$HD/$r.git/info/exclude"
  done
  # site inside the family folder (no 5dive): do not duplicate it in the family history
  case $S/ in "$F"/*) echo "/${S#$F/}/" >> "$HD/family.git/info/exclude";; esac
  "$0" commit "history start" >/dev/null; echo "History: enabled ($HD)";;
commit)
  [ -d "$HD" ] || exit 0
  for r in family site; do
    [ -d "$HD/$r.git" ] || continue
    g $r add -A >/dev/null 2>&1 || continue
    g $r diff --cached --quiet && continue
    g $r commit -q -m "${2:-edit}" && echo "$r: $(g $r log -1 --format='%h %s')"
  done; exit 0;;
log)
  if [ -n "${2:-}" ]; then r=$(repo_of "$(abs "$2")"); g $r log --format='%h %ad %s' --date=format:'%d.%m %H:%M' -- "$(abs "$2")"
  else for r in family site; do echo "== $r"; g $r log --format='%h %ad %s' --date=format:'%d.%m %H:%M' | head -20; done; fi;;
restore)
  [ $# -eq 3 ] || { sed -n '5,8p' "$0"; exit 2; }
  p=$(abs "$3"); r=$(repo_of "$p"); "$0" commit "before restoring $3" >/dev/null
  g $r checkout "$2" -- "$p" && "$0" commit "restored $3 to $2";;
*) sed -n '2,8p' "$0"; exit 2;;
esac
