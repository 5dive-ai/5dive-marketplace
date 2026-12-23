#!/usr/bin/env bash
# Root's HTTP leak probe: ask every site this server serves for the files and
# pages that must never answer a stranger, and name each one that does.
#
# leakprobe.sh [--site=<name>]... [--json] [--lines] [--max-age=<seconds>]
#   sites: every --site, the address of every route 5dive route ls knows (a site under
#          a path, like example.com/shop/, is asked there and not only at the top), the names the web log
#          shows this server answered for (5dive guard look web), and the
#          public names in ~/security/*/scope.md.
#   --lines      one "leak <url> <what>" line per leak (the watch's new-signal format)
#   --max-age=N  reuse the last result if it is younger than N seconds AND the web
#                config has not changed since (the watch runs it this way); a route
#                or Caddy change re-probes on the next pass.
# A path counts only when the answer is the real thing: it must differ from what
# the site answers for a random path (a page that answers 200 to everything is
# not a leak) and carry that file's shape (an .env has NAME=value lines, a user
# list has "slug" fields). The body is never printed or kept: only the URL, the
# status and what it exposes.
set -u
D=$HOME/security/posture; mkdir -p "$D"; chmod 700 "$D" 2>/dev/null
mode=report; maxage=0; sites=()
for a in "$@"; do case $a in
  --site=*) sites+=("${a#*=}") ;; --json) mode=json ;; --lines) mode=lines ;;
  --max-age=*) maxage=${a#*=} ;;
esac; done
CACHE=$D/leakprobe.json; STAMP=$D/leakprobe.stamp
UA="5dive-root-leakprobe"

# What makes the web config "changed": the modification times of what serves it.
stamp=$( { stat -c '%n %Y' /etc/caddy/Caddyfile /etc/caddy/*.caddy /etc/caddy/conf.d/* /etc/nginx/sites-enabled/* /etc/apache2/sites-enabled/* 2>/dev/null
           timeout 20 5dive route ls --json 2>/dev/null | jq -c '.data.routes // []' 2>/dev/null; } | sha256sum | cut -c1-16)

if [ "$maxage" -gt 0 ] && [ -s "$CACHE" ] && [ "$(cat "$STAMP" 2>/dev/null)" = "$stamp" ] \
   && [ $(( $(date +%s) - $(stat -c %Y "$CACHE") )) -lt "$maxage" ]; then
  res=$(cat "$CACHE")
else
  # every name this server answers for
  mapfile -t found < <( {
    printf '%s\n' "${sites[@]:+${sites[@]}}"
    timeout 20 5dive route ls --json 2>/dev/null | jq -r '.data.routes[]? | (.url // .domain // .host // .name // empty)' 2>/dev/null
    timeout 60 5dive guard look web --json 2>/dev/null | jq -r '.data.hosts[]?.host, .data.routes[]?' 2>/dev/null
    grep -hoE '^Public names:[[:space:]]*.*' "$HOME"/security/*/scope.md 2>/dev/null | sed 's/^Public names:[[:space:]]*//' | tr ', ' '\n\n'
    [ -r /etc/caddy/Caddyfile ] && grep -hoE '^[[:space:]]*([a-z0-9-]+\.)+[a-z]{2,}([[:space:]]*,[[:space:]]*([a-z0-9-]+\.)+[a-z]{2,})*[[:space:]]*\{' /etc/caddy/Caddyfile | tr -d '{ ' | tr ',' '\n'
  } | sed -E 's#^https?://##; s#[?\#].*##; s#/+$##' | awk '{ h = $0; sub(/\/.*/, "", h); print tolower(h) substr($0, length(h) + 1) }' | grep -E '^([a-z0-9-]+\.)+[a-z]{2,}(/[A-Za-z0-9._-]+)*$' | sort -u | head -n 40)

  # path | shape the body must carry (ERE, case-insensitive) | what it exposes
  read -r -d '' PROBES <<'EOF'
/.env|^[A-Z0-9_]+=|the app's secrets file (.env)
/.env.local|^[A-Z0-9_]+=|a local secrets file (.env.local)
/.env.production|^[A-Z0-9_]+=|the production secrets file
/.git/config|\[core\]|the code's git settings; often the whole source can be downloaded
/.git/HEAD|^ref: refs/|the code's git folder; often the whole source can be downloaded
/.htaccess|RewriteEngine|RewriteRule|<IfModule|Require |Deny from|Options |AuthUserFile|the server's access rules (.htaccess), which name protected paths
/.htpasswd|^[^:[:space:]]+:\$|^[^:[:space:]]+:\{SHA\}|password hashes (.htpasswd)
/.user.ini|^[a-z_.]+[[:space:]]*=|PHP settings (.user.ini)
/.DS_Store|Bud1|a folder listing (.DS_Store)
/wp-config.php.bak|DB_PASSWORD|a copy of the WordPress config with the database password
/wp-config.php~|DB_PASSWORD|an editor copy of the WordPress config with the database password
/wp-content/debug.log|PHP (Notice|Warning|Fatal|Deprecated)|WordPress's debug log (paths, errors, sometimes data)
/debug.log|PHP (Notice|Warning|Fatal|Deprecated)|a debug log
/?rest_route=/wp/v2/users|"slug"[[:space:]]*:|the WordPress user list (login names) through ?rest_route=
/?rest.route=/wp/v2/users|"slug"[[:space:]]*:|the WordPress user list through ?rest.route=
/index.php?rest_route=/wp/v2/users|"slug"[[:space:]]*:|the WordPress user list through /index.php?rest_route=
/wp-json/wp/v2/users|"slug"[[:space:]]*:|the WordPress user list (login names)
/?author=1|author|a WordPress login name through ?author=1
/backup.zip|^PK|a backup archive
/backup.sql|INSERT INTO|CREATE TABLE|a database dump
/db.sql|INSERT INTO|CREATE TABLE|a database dump
/dump.sql|INSERT INTO|CREATE TABLE|a database dump
/backup.tar.gz|.|a backup archive
/phpinfo.php|phpinfo\(\)|PHP Version|the PHP configuration page
/server-status|Apache Server Status|Server uptime|the web server's live status page
EOF
  # a --site given with its scheme (http://127.0.0.1:8080) is probed as written
  for s in "${sites[@]:+${sites[@]}}"; do case $s in *://*) found+=("$s") ;; esac; done
  out=$(mktemp); n=0
  for s in "${found[@]:+${found[@]}}"; do
    case $s in *://*) base=${s%/} ;; *) base="https://$s" ;; esac
    # what the site answers for a path that cannot exist: a 200 that looks the same is not a leak
    rnd="/root-probe-$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    soft=$(curl -sk -A "$UA" -m 10 -o - -w '\n%{http_code}' "$base$rnd" 2>/dev/null | tail -c 65536 | sha256sum | cut -c1-16)
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      # <path>|<shape, which may hold | itself>|<what it exposes>
      path=${line%%|*}; rest=${line#*|}; what=${rest##*|}; shape=${rest%|*}
      n=$((n + 1))
      body=$(mktemp)
      code=$(curl -sk -A "$UA" -m 10 --max-filesize 1048576 -o "$body" -w '%{http_code}' "$base$path" 2>/dev/null) || code=000
      if [ "${code#2}" != "$code" ]; then
        h=$( { cat "$body"; printf '\n%s' "$code"; } | tail -c 65536 | sha256sum | cut -c1-16)
        if [ "$h" != "$soft" ] && head -c 262144 "$body" | grep -aqiE -- "$shape"; then
          if [ "$path" = "/?author=1" ]; then   # an author archive is a leak only when it names the login
            head -c 262144 "$body" | grep -aqiE 'class="[^"]*author|/author/[a-z0-9_-]+' || { rm -f "$body"; continue; }
          fi
          jq -cn --arg u "$base$path" --arg c "$code" --arg w "$what" '{url:$u, status:($c|tonumber), what:$w}' >> "$out"
        fi
      fi
      rm -f "$body"
    done <<< "$PROBES"
  done
  res=$(jq -cs --argjson n "$n" --argjson sites "$(printf '%s\n' "${found[@]:+${found[@]}}" | jq -Rcs 'split("\n")|map(select(length>0))')" \
        '{leaks:., probes:$n, sites:$sites}' "$out")
  rm -f "$out"
  printf '%s\n' "$res" > "$CACHE"; printf '%s\n' "$stamp" > "$STAMP"
fi

case $mode in
  json)  printf '%s\n' "$res" ;;
  lines) printf '%s' "$res" | jq -r '.leaks[] | "leak \(.url) \(.what)"' ;;
  *) printf '%s' "$res" | jq -r '"Probed \(.sites|length) sites, \(.probes) requests: \(.sites|join(", "))",
                                  (.leaks[] | "LEAK \(.status) \(.url): \(.what)"),
                                  (if (.sites|length)==0 then "NOT CHECKED: no site found to probe (no route, no web log names, no scope.md names)" else empty end)' ;;
esac
