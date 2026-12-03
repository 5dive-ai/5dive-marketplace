#!/usr/bin/env bash
# A code for the family site: OFF by default, on only when the owner asks.
# It only keeps search engines and robots out, it is not privacy: always 4 digits (the page enters by itself after the 4th).
# password.sh [<4 digits>]  turn on (no argument: makes up 4 digits); password.sh off  turn off.
# Needs root: edits /etc/caddy/Caddyfile (a cookie rule inside "handle /s/* {").
# Without root it writes the ready piece to $FAMILY_DIR/itogi/parol-caddy.txt: hand it to the box admin.
# The login page comes from <site_dir>/.vhod-template.html (translated with the site), else the skill's site/vhod/.
set -eu
H=$(cd "$(dirname "$0")" && pwd); . "$H/lib.sh"
pw=${1:-$(tr -dc 0-9 </dev/urandom | head -c4)}
if [ "$pw" != off ]; then case $pw in [0-9][0-9][0-9][0-9]) ;; *) echo "The code is exactly 4 digits (or off)"; exit 1;; esac; fi
S=$(sed -n 's/^site_dir=//p' "$F/pages.conf"); R=$(dirname "$(dirname "$S")"); me=$(basename "$(dirname "$S")"); site=$(basename "$S")
ck=fam_$(echo "$site" | tr -c 'a-z0-9\n' _); G=$R/$me/vhod-$site
CF=/etc/caddy/Caddyfile
if [ "$pw" = off ]; then
  if sudo -n true 2>/dev/null && [ -f "$CF" ]; then
    sudo cp "$CF" "$CF.bak-letopisets-$(date +%s)"
    sudo python3 -c 'import sys,re;p,k=sys.argv[1:3];s=open(p).read();open(p,"w").write(re.sub(r"\n[ \t]*# letopisets-pass:begin "+re.escape(k)+r"\n.*?# letopisets-pass:end "+re.escape(k),"",s,flags=re.S))' "$CF" "$me/$site"
    sudo caddy validate --config "$CF" --adapter caddyfile >/dev/null && sudo systemctl reload caddy && echo "Code removed: the site opens without a password." || { echo "Caddy rejected the edit: restore from $CF.bak-letopisets-*"; exit 1; }
  else echo "No root: ask the box admin to delete the lines in $CF between \"# letopisets-pass:begin $me/$site\" and \"# letopisets-pass:end $me/$site\", then caddy validate and systemctl reload caddy."; fi
  exit 0
fi
VT=$S/.vhod-template.html; [ -f "$VT" ] || VT=$H/../site/vhod/index.html
mkdir -p "$G"; sed -e "s#{{COOKIE}}#$ck#g" -e "s#{{LEN}}#${#pw}#g" "$VT" > "$G/index.html"; chmod -R a+rX "$G"
snip="        # letopisets-pass:begin $me/$site
        @lock_$ck {
            path /s/$me/$site /s/$me/$site/*
            not header Cookie *$ck=$pw*
        }
        header @lock_$ck Cache-Control \"no-store\"
        rewrite @lock_$ck /s/$me/vhod-$site/index.html
        # letopisets-pass:end $me/$site"
if sudo -n true 2>/dev/null && [ -f "$CF" ]; then
  sudo cp "$CF" "$CF.bak-letopisets-$(date +%s)"
  sudo python3 - "$CF" "$me/$site" "$snip" <<'PY'
import sys,re
p,key,snip=sys.argv[1:4]; s=open(p).read()
s=re.sub(r'\n[ \t]*# letopisets-pass:begin '+re.escape(key)+r'\n.*?# letopisets-pass:end '+re.escape(key),'',s,flags=re.S)
i=s.find('handle /s/* {')
if i<0: sys.exit('no handle /s/* block in the Caddyfile')
j=s.index('\n',i); s=s[:j+1]+snip+'\n'+s[j+1:]; open(p,'w').write(s)
PY
  sudo caddy validate --config "$CF" --adapter caddyfile >/dev/null && sudo systemctl reload caddy && state="on" || { echo "Caddy rejected the edit: restore from $CF.bak-letopisets-*"; exit 1; }
else
  mkdir -p "$F/itogi"; printf '%s\n' "Insert into $CF right after the line \"handle /s/* {\", then: caddy validate --config $CF && systemctl reload caddy" "$snip" > "$F/itogi/parol-caddy.txt"
  state="NOT on: no root. The piece for the box admin: $F/itogi/parol-caddy.txt (on 5dive: a task for the admin agent)"
fi
echo "Code: $pw: $state
Login page: $G
Check: without the cookie the site serves the login page, with \"Cookie: $ck=$pw\" the site.
A 5dive update can wipe the Caddyfile edit: check after an update and re-run if needed."
