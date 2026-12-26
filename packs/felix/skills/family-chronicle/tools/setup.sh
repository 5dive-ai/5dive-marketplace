#!/usr/bin/env bash
# The chronicler's day one (safe to re-run): family folder, site from the template, pages.conf,
# the Stop hook in ~/.claude/settings.json, the daily check task, the weekly "Interesting facts" task, the weekly leads sweep, pages-junk.txt.
# setup.sh [--dir=$HOME/family] [--tz=Europe/Moscow] [--site=family] [--lang=<the family's language code: ru, en, pl, uk, de…>]
# Then translate every visible word of the site into that language, then per branch: branch-add.sh <id> "<Name>".
set -eu
H=$(cd "$(dirname "$0")" && pwd); T=$H/../site
dir=$HOME/family; tz=$(cat /etc/timezone 2>/dev/null || echo UTC); site=family; lang=
for a in "$@"; do case $a in --dir=*) dir=${a#*=};; --tz=*) tz=${a#*=};; --site=*) site=${a#*=};; --lang=*) lang=${a#*=};; esac; done
F=$dir; export FAMILY_DIR=$F; mkdir -p "$F"/{memories,reports,docs,itogi,.pages-ack}
[ "$F" = "$HOME/family" ] || echo "$F" > "$HOME/.letopisets-family-dir"
mk() { [ -f "$F/$1" ] || printf '%s\n' "$2" > "$F/$1"; }
mk README.md "# Family: what is known
For the chronicler only. Onto the pages only with labels and without the living.
Owner's time zone: $tz

## Branch: <Name> (id: <id>)
### Known (every line with a label: document / family memory / version · ~N% / guess)
### Open
### Do not ask"
mk questions.md "# Open questions to the family (one at a time; remove answered ones)"
mk captcha-queue.md "# Waiting for one owner login/captcha (run them all at once after one button)
| Site | What to search | For which branch |"
mk pisma-kuda-pisat.md "# Where to write (do NOT send: a list for the family)
| # | Archive | Reference (fond/opis/delo, folios) | What we ask | Why | Checked online (N of M) | Draft |"
mk living.txt "# Living people: \"Name Surname\" per line, owner first; also the first name or nickname you call the owner and each storyteller, on its own line. Their names will not pass onto the pages or the feed."
# page hygiene phrases (pages-lint.py, run by the Stop hook): the family's own copy, translate it with the site
[ -f "$F/pages-junk.txt" ] || cp "$H/pages-junk.default.txt" "$F/pages-junk.txt"
[ -f "$F/.pages-ack/memories" ] || date +%s > "$F/.pages-ack/memories"

C=$F/pages.conf
if [ ! -f "$C" ]; then
  me=$(whoami); me=${me#agent-}; tail=$(tr -dc a-z0-9 </dev/urandom | head -c4)
  dom=$(sed -n 's/^FIVE_DOMAIN=//p' /etc/5dive/provisioning.env 2>/dev/null | head -1)
  R=${SITES_ROOT:-/srv/sites}
  if [ -d "$R" ] && mkdir -p "$R/$me/$site-$tail" 2>/dev/null; then
    S=$R/$me/$site-$tail; url=${dom:+https://$dom/s/$me/$site-$tail/}
  else S=$F/site; url=; fi
  printf '%s\n' "# Report → pages check. branch-add.sh adds the branches." \
    "site_dir=$S" "site_url=$url" "tz=$tz" "lang=$lang" "tree=tree.html" "news=news.json" "gedcom=drevo.ged" \
    "# labels in the site's language: document|family memory|version|guess (news-add.sh accepts only these)" \
    "labels=document|family memory|version|guess" \
    "# nothing_found=<the phrase \"nothing found\" in the site's language, as a regex; news-add.sh refuses it>" \
    "# kin=son:<word>|daughter:<word>|… tree-caption words for GEDCOM, only if your language is not built in (gedcom-export.py)" \
    "# branch | report | branch page | full-tree anchor" > "$C"
fi
. "$H/lib.sh"
mkdir -p "$S"
[ -f "$S/index.html" ] || { for f in index.html tree.html tree-data.js tree-chart.js tree-fan.js style.css news.js invite.js site.js news.json; do cp "$T/$f" "$S/"; done
  mkdir -p "$S/img"; cp "$T"/img/* "$S/img/"; cp "$T/branch.html" "$S/.branch-template.html"; new_site=1; }
# sites made before site.js / img/ existed: add the shared script and the quill picture (never overwrite)
"$H/site-refresh.sh" "$S"   # shared look: template fixes reach this site
[ -f "$S/site.js" ] || cp "$T/site.js" "$S/"; mkdir -p "$S/img"; [ -f "$S/img/chronicler.svg" ] || cp "$T/img/chronicler.svg" "$S/img/"
# the chronicler's portrait on the chronicler cards (else a drawn quill shows)
if [ ! -f "$S/img/chronicler.png" ] && [ -f "$HOME/.claude/avatar.png" ]; then
  convert "$HOME/.claude/avatar.png" -resize 192x192^ -gravity center -extent 192x192 "$S/img/chronicler.png" 2>/dev/null || cp "$HOME/.claude/avatar.png" "$S/img/chronicler.png"; fi
[ -f "$S/.branch-template.html" ] || cp "$T/branch.html" "$S/.branch-template.html"
[ -f "$S/.vhod-template.html" ] || cp "$T/vhod/index.html" "$S/.vhod-template.html"   # login page for password.sh
# language: <html lang> and og:locale on a fresh site; the words themselves are translated by the chronicler
if [ -n "$lang" ] && [ -n "${new_site:-}" ]; then
  loc=$(locale -a 2>/dev/null | grep -m1 -i "^${lang}_[a-z][a-z]\.utf" | cut -d. -f1); loc=${loc:-$lang}
  for f in index.html tree.html .branch-template.html .vhod-template.html; do sed -i "s/<html lang=\"en\">/<html lang=\"$lang\">/; s/content=\"en_US\"/content=\"$loc\"/" "$S/$f"; done
fi
# link previews (Telegram, WhatsApp): site address in the og tags, placeholder og.jpg 1200×630 (replace with a scan: og-image.sh; re-run after translating the title)
for f in index.html tree.html; do if [ -n "$URL" ]; then sed -i "s#SITE_URL#$URL#g" "$S/$f"; else sed -i '/SITE_URL/d' "$S/$f"; fi; done
ttl=$(sed -n 's:.*<title>\(.*\)</title>.*:\1:p' "$S/index.html" | head -1)
# placeholder only (.og-title marks it): redrawn when the title changes; a real scan from og-image.sh is never touched
if { [ ! -f "$S/og.jpg" ] || { [ -f "$S/.og-title" ] && [ "$(cat "$S/.og-title")" != "$ttl" ]; }; } && command -v convert >/dev/null; then
  convert -size 1200x630 xc:'#f6f1e7' -fill '#8a2b1f' -draw 'rectangle 0,600 1200,630' \
    -fill '#2a2420' -font DejaVu-Serif -pointsize 96 -gravity center -annotate +0-20 "$ttl" "$S/og.jpg" 2>/dev/null && printf '%s' "$ttl" > "$S/.og-title" || true
fi
# the template's My-apps redirect is for the pack app only, never the family site itself
sed -i '/data-app-redirect/d' "$S/index.html"
chmod -R a+rX "$S"
# My apps: the pack's "family" app shows the example family until site/ exists, then opens the family's own site.
# A link, not a copy: a pack update rewrites the app's own files but never touches site/.
A=${FAMILY_APP_DIR:-$HOME/apps/family}; app="no pack app ($A): give the family the site address instead"
if [ -d "$A" ]; then
  if [ -L "$A/site" ] || [ ! -e "$A/site" ]; then ln -sfn "$S" "$A/site"; app="the family app now opens this site"
  else app="$A/site exists and is not a link: left alone"; fi
fi
hist=$("$H/history.sh" init)

# Stop hook: appended to existing hooks, never replacing them
st=$HOME/.claude/settings.json; cmd=$H/pages-check.sh; mkdir -p "$HOME/.claude"; [ -f "$st" ] || echo '{}' > "$st"
if jq -e --arg c "$cmd" '[.hooks.Stop[]?.hooks[]?.command] | index($c) != null' "$st" >/dev/null; then hook="already there"
else cp "$st" "$st.bak-$(date +%s)"
  jq --arg c "$cmd" '.hooks.Stop = ((.hooks.Stop // []) + [{hooks:[{type:"command",command:$c,timeout:15}]}])' "$st" > "$st.new" && cat "$st.new" > "$st" && rm -f "$st.new"
  hook="added: works after the agent restarts"; fi

# daily check: one recurring task, no verifier
task="no 5dive: set a reminder yourself"
if command -v 5dive >/dev/null; then
  me=$(whoami); me=${me#agent-}
  if 5dive task ls --all --json 2>/dev/null | grep -qE 'ежедневная сверка страниц|daily pages check'; then task="already there"
  else body=$(sed "s#{{H}}#$H#g" "$H/daily-check.txt")
    5dive task add "Chronicler: daily pages check" --assignee="$me" --recurring="0 21 * * *" --tz="$tz" \
      --priority=low --no-verify --body="$body" >/dev/null && task="filed (21:00 $tz)" || task="NOT filed: file it by hand from daily-check.txt"
  fi
fi
# weekly "Interesting facts": one more recurring task, Sunday 20:00, no verifier
facts="no 5dive: set a weekly reminder yourself"
if command -v 5dive >/dev/null; then
  me=$(whoami); me=${me#agent-}
  if 5dive task ls --all --json 2>/dev/null | grep -qE 'weekly interesting facts|еженедельные интересные факты'; then facts="already there"
  else body=$(sed "s#{{H}}#$H#g" "$H/weekly-facts.txt")
    5dive task add "Chronicler: weekly interesting facts" --assignee="$me" --recurring="0 20 * * 0" --tz="$tz" \
      --priority=low --no-verify --body="$body" >/dev/null && facts="filed (Sunday 20:00 $tz)" || facts="NOT filed: file it by hand from weekly-facts.txt"
  fi
fi
# weekly leads sweep: one more recurring task, Saturday 11:00, no verifier; it only OFFERS checks, research starts on the owner's pick
leads="no 5dive: set a weekly reminder yourself"
if command -v 5dive >/dev/null; then
  me=$(whoami); me=${me#agent-}
  if 5dive task ls --all --json 2>/dev/null | grep -qE 'weekly leads sweep|еженедельный разбор зацепок'; then leads="already there"
  else body=$(sed "s#{{H}}#$H#g" "$H/weekly-leads.txt")
    5dive task add "Chronicler: weekly leads sweep" --assignee="$me" --recurring="0 11 * * 6" --tz="$tz" \
      --priority=low --no-verify --body="$body" >/dev/null && leads="filed (Saturday 11:00 $tz)" || leads="NOT filed: file it by hand from weekly-leads.txt"
  fi
fi
echo "Family folder: $F
Site: $S ${URL:+→ $URL}
My apps: $app
Site language: ${lang:-not set (pass --lang=<code>)}
Check hook: $hook
$hist
Daily check: $task
Weekly facts: $facts
Weekly leads: $leads
Next: translate every visible word of the site into the family's language: index.html (with its <template id=\"branch-card\">),
tree.html (its legend) and the \"ui\" block of tree-data.js, .branch-template.html, .vhod-template.html, the data-* words
(news box, invite blocks, <body data-contents/data-close/data-demo-note>, the font switch data-big), labels= and nothing_found= in pages.conf,
and the phrases in $F/pages-junk.txt (the page hygiene check: translate them into the site's language).
The template shows an INVENTED example family (blocks with data-demo): replace each with the family's own or delete it;
branch-add.sh removes the example branch cards and empties the example tree-data.js (ui kept), pages-ack.sh refuses while any are left.
Then: names of the living into $F/living.txt; per branch $H/branch-add.sh <id> \"<Name>\".
No site password. If the owner asks: $H/password.sh (4 digits); off: $H/password.sh off.
My apps title in the family's language: 5dive route set family --title=\"<Family history, translated>\"; once the surname is known: --title=\"<The Surname family, translated>\".
First contact: SKILL.md, Day one, steps 5-7."
