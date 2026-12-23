#!/usr/bin/env bash
# Root's live watch, once per box (safe to re-run): folders, a checked watch.conf, and the
# every-minute line in this seat's OWN crontab. Re-run it after editing watch.conf.
# setup.sh [--dir=$HOME/security/watch] [--default] [--merge-defaults] [--off]
#   --default  no watch.conf yet: start from tools/default.conf (the on-hire watch, live at once).
#              An existing watch.conf is never replaced.
#   --merge-defaults  an existing watch.conf gets each default signal it has never been
#              offered (by name, once: a line you deleted after that stays deleted).
set -eu
H=$(cd "$(dirname "$0")" && pwd)
W=$HOME/security/watch; off=; dflt=; merge=
for a in "$@"; do case $a in --dir=*) W=${a#*=};; --off) off=1;; --default) dflt=1;; --merge-defaults) merge=1;; esac; done
TAG="# 5dive-root-watch"
mkdir -p "$W/state"; chmod 700 "$W"
others=$(crontab -l 2>/dev/null | grep -vF "$TAG" || true)
if [ -n "$off" ]; then
  printf '%s\n' "$others" | grep . | crontab - || crontab -r 2>/dev/null || true
  echo "Watch: off (state and signs.log kept in $W)"; exit 0
fi
if [ ! -s "$W/watch.conf" ] && [ -n "$dflt" ]; then
  install -m 600 "$H/default.conf" "$W/watch.conf"; echo "Started from the default watch (tools/default.conf): tailor it after the study."
fi
if [ -s "$W/watch.conf" ] && [ -n "$merge" ]; then
  offered=$W/state/defaults-offered; touch "$offered"
  # first merge: what is in watch.conf now, and the first default set (a line deleted from
  # it was the owner's or Root's choice), count as offered
  [ -s "$offered" ] || { grep -vE '^[[:space:]]*(#|$)' "$W/watch.conf" | awk '{print $2}'; printf '%s\n' logins users keys ports cron ssh-fails; } >> "$offered"
  grep -vE '^[[:space:]]*(#|$)' "$H/default.conf" | while read -r kind name rest; do
    grep -qxF "$name" "$offered" && continue
    echo "$name" >> "$offered"
    awk -v n="$name" '$2 == n {f=1} END {exit !f}' "$W/watch.conf" && continue
    printf '%s %s %s\n' "$kind" "$name" "$rest" >> "$W/watch.conf"; echo "Added the default signal '$name' to your watch.conf."
  done
fi
if [ ! -s "$W/watch.conf" ]; then
  echo "no watch.conf yet: study the box and write $W/watch.conf (watch SKILL.md format) first" >&2; exit 3
fi
# The installed copy is what cron runs, so a skill refresh never leaves the box unwatched.
install -m 700 "$H/watch.sh" "$W/watch.sh"
if ! out=$(WATCH_DIR=$W "$W/watch.sh" --check); then
  printf '%s\n' "$out" >&2
  echo "watch.conf has problems above: fix them and run setup.sh again (nothing was scheduled)" >&2; exit 2
fi
line="* * * * * PATH=/usr/local/bin:/usr/bin:/bin WATCH_DIR=$W $W/watch.sh >/dev/null 2>&1 $TAG"
if crontab -l 2>/dev/null | grep -qxF "$line"; then cron="already there"
else { [ -n "$others" ] && printf '%s\n' "$others"; echo "$line"; } | crontab - && cron="added (every minute)" || cron="NOT added: crontab refused, tell the team lead"; fi

# The one line for the owner, in plain words, from what watch.conf watches.
what=$(grep -vE '^[[:space:]]*(#|$)' "$W/watch.conf" | while read -r kind name rest; do
  case "$kind:$rest" in
    rate:*auth-fails*) echo "repeated failed logins" ;;
    rate:*) echo "bursts of $name" ;;
    new:*guard:ports*) echo "newly opened ports" ;;
    new:*guard:users*) echo "new user accounts" ;;
    new:*guard:keys*) echo "new login keys" ;;
    new:*guard:cron*) echo "new scheduled jobs" ;;
    new:*guard:logins*) echo "logins from a new place" ;;
    new:*posture.sh*) echo "secret files anyone can read, ports open past the firewall, web leaks and bad skills other agents install" ;;
    new:*recheck.sh*) echo "fixes that come undone" ;;
    new:*files:*) echo "changed site files" ;;
    new:*) echo "new $name" ;;
    deploy:*) echo "every code change" ;;
    flaw:*) echo "newly known flaws in the app's libraries" ;;
  esac; done | awk '!s[$0]++' | paste -sd',' | sed 's/,/, /g; s/\(.*\), /\1 and /')
acts=$(grep -vE '^[[:space:]]*(#|$)' "$W/watch.conf" | grep -oE '[[:space:]]act=block-(ip|port|user|key)' | sort -u | sed '
  s/.*block-ip/addresses that keep trying to break in/; s/.*block-port/newly opened ports/
  s/.*block-user/new user accounts/; s/.*block-key/new login keys/' | paste -sd',' | sed 's/,/, /g; s/\(.*\), /\1 and /')
blocks="nothing is blocked without your yes."
[ -n "$acts" ] && blocks="after that, once you turn blocking on, I block $acts at once, and each block lifts by itself in 24 hours."
live=$(grep -cE '^[^#]*[[:space:]]live([[:space:]]|$)' "$W/watch.conf" || true)
echo "Folder: $W
Watcher: $cron
$out
Tell the owner, one line: \"I now watch this server every minute for $what. For the first week I only take notes; $blocks\""
[ "${live:-0}" -gt 0 ] && echo "Note: $live signal(s) already live (the owner said go live now)."
echo "Next: ask with 5dive guard ask <step> only for the steps this box needs (watch SKILL.md, \"Turning blocks on\")."
