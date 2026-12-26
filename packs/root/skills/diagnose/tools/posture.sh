#!/usr/bin/env bash
# Root's posture sweep: one read of the whole server, every finding located.
#
# posture.sh [--ids] [--no-probe] [--fresh] [--max-age=<seconds>]
#   default   writes ~/security/posture/<date>.md (the report) and latest.json,
#             prints the report
#   --ids     one "<check> <where>" line per finding (the watch's new-signal format)
#   --no-probe  skip the HTTP leak probe
#   --fresh   ask every site again too, not the leak probe's last hour (recheck.sh --fixed)
#   --max-age=N reuse latest.json if younger than N seconds (the watch and recheck.sh)
#
# Sources, each one said in CHECKED or NOT CHECKED, never silently skipped:
#   1. 5dive guard look posture   root's view: who can read each secret file, sshd's
#                                 real settings, ports against the firewall, sudoers,
#                                 root's PATH, what root runs
#   2. this seat's own reach      a secret file THIS account can open is open to every
#                                 account like it: the positive control for 1, and the
#                                 whole file sweep when 1 is not available
#   3. 5dive guard look web       the access log: leaks that answered 2xx, sources
#                                 refused 15+ times
#   4. 5dive guard look skills    every agent's installed skills, read, never run: one
#                                 that installs a name nobody owns, pipes a download
#                                 into a shell, hides text, or asks for keys
#   5. leakprobe.sh               every served site asked for .env, .git, .htaccess,
#                                 WordPress user lists, backups
# With --ids, a sweep that lost root's view exits 3 and says why (it ran out of time, or an
# earlier sweep on this server had it): the watch and recheck.sh then say "could not check"
# instead of reading the shorter list as clean. The report is still written.
# Never prints a secret: a path, a line number, a mode, who can reach it.
set -u
H=$(cd "$(dirname "$0")" && pwd)
D=$HOME/security/posture; mkdir -p "$D"; chmod 700 "$D" 2>/dev/null
ids=; probe=1; maxage=0; probeage=3600; seenonly=
for a in "$@"; do case $a in --ids) ids=1 ;; --no-probe) probe= ;; --fresh) probeage=0 ;; --seen-ids) seenonly=1 ;; --max-age=*) maxage=${a#*=} ;; esac; done
L=$D/latest.json
HAD=$D/root-view-seen   # a sweep on this server has had root's view
ROOT_WAIT=${POSTURE_ROOT_WAIT:-180}   # seconds; the watch gives the whole sweep 300
# a server swept before this file existed: that view's own control line says it ran
[ -e "$HAD" ] || { [ -s "$L" ] && jq -e 'any(.checked[]?; startswith("control: an ordinary account reads"))' "$L" >/dev/null 2>&1 && : > "$HAD"; }

list_ids() { jq -r '.items[] | select(.sev != "low") | "\(.check) \(.where | split(" ")[0])"' "$L" | sort -u; }
# Every id a sweep ever listed: recheck.sh records a fix only for one of these.
note_ids() { { cat "$D/seen-ids" 2>/dev/null; [ -s "$L" ] && list_ids; } | sort -u | tail -n 5000 > "$D/seen-ids.t" && mv -f "$D/seen-ids.t" "$D/seen-ids"; }
emit() {
  if [ -n "$ids" ]; then
    list_ids
    local lost; lost=$(jq -r '.root_lost // empty' "$L")
    if [ -n "$lost" ]; then echo "posture.sh: incomplete, $lost" >&2; exit 3; fi
  else
    cat "$D/$(date -u +%F).md" 2>/dev/null || jq -r '.items[] | "[\(.sev)] \(.check): \(.where)"' "$L"
  fi
}
if [ -n "$seenonly" ]; then note_ids; exit 0; fi
if [ "$maxage" -gt 0 ] && [ -s "$L" ] && [ $(( $(date +%s) - $(stat -c %Y "$L") )) -lt "$maxage" ]; then emit; exit 0; fi

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
: > "$T/items"; : > "$T/checked"; : > "$T/not"
item() { jq -cn --arg s "$1" --arg c "$2" --arg w "$3" --arg o "$4" --arg y "$5" --arg f "$6" --arg r "$7" \
           '{sev:$s, check:$c, where:$w, who:$o, why:$y, fix:$f, rebreak:$r}' >> "$T/items"; }
checked() { printf '%s\n' "$1" >> "$T/checked"; }
notc() { printf '%s\n' "$1" >> "$T/not"; }
# A view that did not answer proves nothing closed: its findings from the last sweep stay
# listed, or the watch would read them as closed now and opened again next time.
keep() { # regex of the view's checks, the view's name
  local k; k=$(jq -c --arg r "$1" '.items[] | select(.check | test($r))' "$L" 2>/dev/null)
  [ -n "$k" ] || return 0
  printf '%s\n' "$k" >> "$T/items"; notc "$2: $(grep -c . <<< "$k") finding(s) above are from an earlier sweep, not looked at again now"
}

# ---- 1. root's view
root_ok=; root_lost=
out=$(timeout "$ROOT_WAIT" 5dive guard look posture --json 2>/dev/null); rootrc=$?
if [ "$rootrc" = 0 ] && printf '%s' "$out" | jq -e '.data.items' >/dev/null 2>&1; then
  root_ok=1; : > "$HAD"
  printf '%s' "$out" | jq -c '.data.items[]' >> "$T/items"
  printf '%s' "$out" | jq -r '.data.checked[]' >> "$T/checked"
  printf '%s' "$out" | jq -r '.data.not_checked[]' >> "$T/not"
else
  unseen="The firewall, sshd's drop-ins only root can read, sudoers and what root runs were NOT checked"
  if [ "$rootrc" = 124 ]; then
    root_lost="root's view (5dive guard look posture) ran out of time after $ROOT_WAIT s: the server is busy"
    notc "$root_lost. $unseen; run this again when it is quieter"
  elif [ -e "$HAD" ]; then
    root_lost="root's view (5dive guard look posture) failed with exit code $rootrc, and an earlier sweep here had it"
    notc "$root_lost. $unseen; run that command by hand to see why"
  else
    notc "root's view (5dive guard look posture) did not run: this 5dive is older than the view, or this agent may not use guard. $unseen; ask the team lead to update 5dive"
  fi
fi

# ---- 2. this seat's own reach (always: a file I can open, every account like me can)
me=$(id -un); n=0; mine=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  case "${f##*/}" in *.example|*.sample|*.template|*.dist|*.pub|ssl-cert-snakeoil.key) continue ;; esac
  [ "$(stat -c %U -- "$f" 2>/dev/null)" = "$me" ] && continue          # my own files are mine to read
  case "$f" in /etc/5dive/*|/var/lib/5dive/*) continue ;; esac          # 5dive shares these with its agents by design
  # the shape only, never the value
  case "${f##*/}" in
    *.pem|*.key|id_rsa|id_dsa|id_ecdsa|id_ed25519) grep -qs -- 'PRIVATE KEY' "$f" || continue; lines= ;;
    *) lines=$(head -c 4194304 -- "$f" 2>/dev/null | grep -nIiE '\$2[aby]?\$[0-9]{2}\$[./A-Za-z0-9]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY|sk-[A-Za-z0-9_-]{16,}|sk_(live|test)_[A-Za-z0-9]{10,}|gh[pousr]_[A-Za-z0-9]{30,}|AKIA[0-9A-Z]{16}|^[[:space:]]*(export[[:space:]]+)?[A-Za-z0-9_]*(key|token|secret|passw|pwd|cred|dsn)[A-Za-z0-9_]*[[:space:]]*=[[:space:]]*["'"'"']?[^[:space:]"'"'"'$]{8,}' \
                | grep -viE '^[0-9]+:[^=]*=[[:space:]]*["'"'"']?https?://[^@]*$' | cut -d: -f1 | head -n 12 | paste -sd, -)
       [ -n "$lines" ] || continue ;;
  esac
  n=$((n + 1))
  mode=$(stat -c '%a %U:%G' -- "$f")
  if [ -n "$root_ok" ]; then
    jq -e --arg p "$f" 'select(.check=="secret-file" and (.where|startswith($p + " ")))' "$T/items" >/dev/null 2>&1 && { mine=$((mine + 1)); continue; }
  fi
  item high "secret-file" "${f}${lines:+ lines $lines} (mode $mode)" "this agent, so at least every agent account like it" \
    "this agent opened it without any right to it: so can the other accounts on this server" \
    "5dive guard fix file '$f' --why=\"...\"   (one Apply tap for the owner), or as root: chmod o-rwx '$f'   (if a service reads it as another account, first: chgrp <that service's group> '$f' && chmod g+r '$f')" \
    "A deploy or a tool that rewrites it can bring the mode back: re-check after the next deploy or config change."
done < <(find /etc /srv /opt /var/www /var/backups /home /tmp /usr/local/etc -xdev -maxdepth 7 \
           \( -name node_modules -o -name .git -o -name .cache -o -path /etc/ssl/certs \) -prune -o \
           -type f -readable \( -name '.env' -o -name '.env.*' -o -name '*.env' -o -name '.htpasswd' -o -name '*.pem' -o -name '*.key' \
             -o -name 'id_rsa' -o -name 'id_ecdsa' -o -name 'id_ed25519' -o -name 'credentials.json' -o -name 'wp-config.php' \
             -o -name '.pgpass' -o -name '.my.cnf' -o -name '.netrc' -o -name '.git-credentials' -o -name 'Caddyfile' -o -name '*.caddy' \) \
           -print 2>/dev/null | head -n 5000)
checked "this agent's own reach: ${n} secret-shaped files it could open (owned by others)$([ -n "$root_ok" ] && echo ", ${mine} of them also in root's view (the control: both views see them), the rest added above")"

if [ -z "$root_ok" ]; then   # the little an ordinary account can see of SSH and ports
  pa=""; for f in /etc/ssh/sshd_config.d/*.conf /etc/ssh/sshd_config; do
    [ -e "$f" ] || continue
    if [ ! -r "$f" ]; then notc "SSH: $f is unreadable to this agent, so the password setting may come from it"; continue; fi
    v=$(grep -niE '^[[:space:]]*PasswordAuthentication[[:space:]]+(yes|no)' "$f" | head -n1)
    [ -n "$v" ] && [ -z "$pa" ] && pa="$f:${v%%:*} ${v##*[[:space:]]}"
  done
  case "$pa" in *" yes"|*" YES"|*" Yes")
    item high "ssh-passwords" "sshd PasswordAuthentication yes (set at ${pa% *})" "anyone on the internet who reaches the SSH port" \
      "every account with a password can be guessed; bots try this all day" \
      '5dive guard fix ssh passwords --why="..."   (one Apply tap for the owner; needs a 5dive that lists ssh in: 5dive guard steps)' \
      "sshd keeps the FIRST value it reads: an earlier drop-in or cloud-init can turn it back on" ;;
  esac
  checked "SSH (from the readable files only): ${pa:-no PasswordAuthentication line found, the default applies}"
  # without the firewall a listener is not a finding yet: say which ones and why unknown
  pub=$(ss -Hltn 2>/dev/null | awk '{ n=split($4,p,":"); port=p[n]; a=substr($4,1,length($4)-length(port)-1); gsub(/^\[|\]$/,"",a)
           if (a ~ /^(0\.0\.0\.0|\*|::)$/ && port !~ /^(22|80|443)$/) print port }' | sort -un | paste -sd, -)
  checked "ports: listening on every address besides SSH and web: ${pub:-none}"
  [ -n "$pub" ] && notc "whether the firewall closes ports ${pub}: the firewall needs root's view; until then these are unknown, not open and not closed"
fi

# ---- 3. the web log
if w=$(timeout 120 5dive guard look web --json 2>/dev/null) && printf '%s' "$w" | jq -e '.data' >/dev/null 2>&1; then
  printf '%s' "$w" | jq -c '.data.leaks[] | {sev:"high", check:"leak-served", where:"\(.host)\(.path)",
      who:"anyone: \(.sources) outside source(s) already got it \(.count) time(s)",
      why:"the web server answered \(.status) to a path that should never answer a stranger",
      fix:"block it in the site (Caddy: @leak path /.ht* /.env* /.git/*  respond @leak 404, and for WordPress users: @wpusers query rest_route=/wp/v2/users* plus path /wp-json/wp/v2/users*  respond @wpusers 404), reload, then re-run the leak probe",
      rebreak:"a new site or route that is written without the block; re-probe after every route change"}' >> "$T/items"
  printf '%s' "$w" | jq -c '.data.sources[] | {sev:"low", check:"refused-source", where:.ip,
      who:"\(.refused) refused of \(.requests) requests in the last day", why:"scanning or guessing; it got nothing unless a leak above says otherwise",
      fix:"nothing unless it repeats; a burst is the watch'"'"'s job (5dive guard block ip)", rebreak:""}' >> "$T/items"
  checked "web log: $(printf '%s' "$w" | jq -r '"\(.data.requests) requests read, \(.data.leaks|length) leak-shaped 2xx, \(.data.sources|length) sources refused 15+ times"')"
  printf '%s' "$w" | jq -r '.data.not_checked[]?' >> "$T/not"
else
  notc "web log (5dive guard look web) did not run: older 5dive or no guard rights; traffic was NOT read"
  keep '^(leak-served|refused-source)$' "web log"
fi

# ---- 4. the skills the other agents installed (root reads them; nothing in them is run)
if k=$(timeout 150 5dive guard look skills --json 2>/dev/null) && printf '%s' "$k" | jq -e '.data.items' >/dev/null 2>&1; then
  printf '%s' "$k" | jq -c '.data.items[] | {sev, check, where, who, why, fix, rebreak}' >> "$T/items"
  printf '%s' "$k" | jq -r '.data.checked[]' >> "$T/checked"
  printf '%s' "$k" | jq -r '.data.not_checked[]' >> "$T/not"
else
  notc "the agents' installed skills (5dive guard look skills) were not read: this 5dive is older than the view, or it did not answer"
  keep '^skill-' "installed skills"
fi

# ---- 5. the HTTP leak probe
if [ -n "$probe" ]; then
  if p=$("$H/leakprobe.sh" --json --max-age="$probeage" 2>/dev/null); then
    printf '%s' "$p" | jq -c '.leaks[] | {sev:"high", check:"leak", where:.url, who:"anyone on the internet",
        why:"it answered \(.status) with \(.what)",
        fix:"block the path in the site config (Caddy: respond 404 for it), reload, re-run the leak probe; if it held a password or key, change it too",
        rebreak:"a route or site change that drops the block: the probe re-runs after every web config change"}' >> "$T/items"
    checked "leak probe: $(printf '%s' "$p" | jq -r '"\(.sites|length) sites, \(.probes) requests (dotfiles, .git, .htaccess, WordPress users by ?rest_route= ?rest.route= /index.php?rest_route= /wp-json and ?author=, debug.log, backups)"')"
    notc "the leak probe runs FROM this server: a CDN or firewall in front of a site can answer differently to the outside"
  else
    notc "leak probe did not run"; keep '^leak$' "leak probe"
  fi
fi

jq -cs --slurpfile c <(jq -Rcs 'split("\n")|map(select(length>0))' "$T/checked") --slurpfile n <(jq -Rcs 'split("\n")|map(select(length>0))' "$T/not") \
  --arg lost "$root_lost" '{at:(now|todate), root_lost:$lost, items:(sort_by(if .sev=="high" then 0 elif .sev=="medium" then 1 else 2 end)), checked:$c[0], not_checked:$n[0]}' "$T/items" > "$L.t" && mv -f "$L.t" "$L"
note_ids
chmod 600 "$L"

R="$D/$(date -u +%F).md"
jq -r '
  def n: [.items[] | select(.sev != "low")] | length;
  "# Server posture, \(.at)",
  "STATUS: " + (if n > 0 then "exposed: \(n) finding(s)" else "found nothing in what I checked (controls below)" end),
  "",
  "FINDINGS (most severe first)",
  (.items[] | "- [\(.sev)] \(.check): \(.where)\n  who can use it: \(.who)\n  why it matters: \(.why)\n  fix: \(.fix)" + (if .rebreak != "" then "\n  what undoes the fix: \(.rebreak)" else "" end)),
  (if (.items|length)==0 then "- none" else empty end),
  "",
  "CHECKED",
  (.checked[] | "- \(.)"),
  "",
  "NOT CHECKED",
  (.not_checked[] | "- \(.)")' "$L" > "$R"
chmod 600 "$R"
emit
