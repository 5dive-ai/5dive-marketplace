#!/usr/bin/env bash
# teams/ registry integrity — the guard that MOVED WITH THE ARTIFACT (DIVE-4196).
#
# Team templates used to live in 5dive-ai/5dive and were graded there by
# tests/plugin_contract_unit.sh T13 (index.json vs the files on disk vs
# install.sh's staging list). Two of those three declarations no longer exist:
# nothing is staged and nothing is bundled. What survives is the one that can
# still drift here — index.json advertising a slug the repo does not contain,
# which is exactly #807/#808 (`deploy-team`, `distribution`): the CLI lists the
# slug from the index and then answers "no template" on import.
#
# It is a SET COMPARISON, not a grep for a slug: it reds on the template that
# was ADDED, which is the direction the drift travels.
#
# schemaVersion is checked against the template's OWN `version:` line rather
# than being a second hand-maintained value. The CLI refuses a template whose
# declared version is newer than it can read; if the index said 2 while the file
# said 3, the refusal would fire on the wrong population.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

PASS=0; FAIL=0
t() { # t <name> <expected> <actual>
  if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); printf 'ok   - %s\n' "$1"
  else FAIL=$((FAIL+1)); printf 'FAIL - %s\n       expected: %s\n       actual:   %s\n' "$1" "$2" "$3"; fi
}

[[ -f teams/index.json ]] || { echo "FAIL - teams/index.json missing"; exit 1; }
jq -e '.companies | type == "array" and length > 0' teams/index.json >/dev/null \
  || { echo "FAIL - teams/index.json has no companies[]"; exit 1; }

idx_slugs=$(jq -r '.companies[].slug' teams/index.json | sort)
ondisk=$(cd teams && printf '%s\n' *.5dive.yaml | sed 's/\.5dive\.yaml$//' | sort)
t "T1 index.json advertises exactly the templates teams/ contains" "$ondisk" "$idx_slugs"
t "T2 ...and neither list is empty, so T1 cannot pass by comparing blanks" "yes" \
  "$([[ -n "$idx_slugs" && -n "$ondisk" ]] && echo yes || echo no)"

# Every entry's declared path resolves, and its schemaVersion is the file's own.
bad_path=""; bad_ver=""
while IFS=$'\t' read -r slug path sv; do
  [[ -f "$path" ]] || { bad_path+="$slug "; continue; }
  file_v=$(sed -n 's/^version:[[:space:]]*"\{0,1\}\([0-9][0-9]*\)"\{0,1\}[[:space:]]*$/\1/p' "$path" | head -1)
  [[ "$file_v" == "$sv" ]] || bad_ver+="$slug(index=$sv,file=${file_v:-none}) "
done < <(jq -r '.companies[] | [.slug, (.path // ""), (.schemaVersion|tostring)] | @tsv' teams/index.json)
t "T3 every index entry's path exists" "" "${bad_path% }"
t "T4 every index entry's schemaVersion equals the template's own version:" "" "${bad_ver% }"

# The roster the dashboard renders must be the roster the import provisions.
bad_roster=""
while IFS= read -r slug; do
  idx_keys=$(jq -r --arg s "$slug" '.companies[]|select(.slug==$s)|.roster[].key' teams/index.json | sort | tr '\n' ',')
  yaml_keys=$(sed -n '/^agents:/,$p' "teams/$slug.5dive.yaml" \
    | sed -n 's/^  \([a-z0-9][a-z0-9_-]*\):[[:space:]]*$/\1/p' | sort | tr '\n' ',')
  [[ "$idx_keys" == "$yaml_keys" ]] || bad_roster+="$slug(index=$idx_keys yaml=$yaml_keys) "
done <<<"$idx_slugs"
t "T5 every index roster matches its template's agents block" "" "${bad_roster% }"

# DIVE-5263: the Mini App's Teams chip shows a team only when its lead is a
# character, and it reads that from roster[].pack HERE, not from the template.
# So the index's pack per role must be the template's own `pack:` line.
bad_pack=""
while IFS= read -r slug; do
  idx_packs=$(jq -r --arg s "$slug" '.companies[]|select(.slug==$s)|.roster[]|select(.pack)|"\(.key)=\(.pack)"' teams/index.json | sort | tr '\n' ',')
  yaml_packs=$(sed -n '/^agents:/,$p' "teams/$slug.5dive.yaml" \
    | awk '/^  [a-z0-9][a-z0-9_-]*:[[:space:]]*$/{k=$1; sub(/:$/,"",k)} /^    pack:/{print k"="$2}' | sort | tr '\n' ',')
  [[ "$idx_packs" == "$yaml_packs" ]] || bad_pack+="$slug(index=$idx_packs yaml=$yaml_packs) "
done <<<"$idx_slugs"
t "T6 every index roster pack matches its template's pack: lines" "" "${bad_pack% }"

# DIVE-5297: a team's card on the Mini App is its GROUP photo (lodar 09-30:
# "group photo like ours from 5dive.ai/team"), named by the index's `photo`.
# The card is ~200px wide on a phone, so it ships as a card-size webp, never
# a 2 MB png like the site's own group.png.
PHOTO_MAX_BYTES=300000
bad_photo=""
while IFS=$'\t' read -r slug photo; do
  [[ -z "$photo" ]] && continue
  if [[ "$photo" != teams/photos/*.webp || "$photo" == *..* ]]; then bad_photo+="$slug(path=$photo) "; continue; fi
  [[ -f "$photo" ]] || { bad_photo+="$slug(missing=$photo) "; continue; }
  sz=$(stat -c%s "$photo")
  (( sz <= PHOTO_MAX_BYTES )) || bad_photo+="$slug(${sz}B>${PHOTO_MAX_BYTES}B) "
  [[ "$(head -c 12 "$photo" | tail -c 4)" == "WEBP" ]] || bad_photo+="$slug(not-webp) "
done < <(jq -r '.companies[] | [.slug, (.photo // "")] | @tsv' teams/index.json)
t "T7 every index photo is a card-size webp under teams/photos/ that exists" "" "${bad_photo% }"

# DIVE-5487 (lodar 2026-10-04 "just make lead and group photo so we can show
# all"): the Mini App and the dashboard show EVERY team in this index — one the
# box cannot run is shown with the reason, not hidden — so every entry needs
# what its card is drawn from: one root role whose `pack` is a character in
# packs/ (the face and the name on the card), and a group photo. A new team
# reds here until both land, instead of shipping a faceless card.
no_lead=""
while IFS=$'\t' read -r slug pack; do
  [[ -n "$pack" && -f "packs/$pack/avatar.png" ]] || no_lead+="$slug(lead=${pack:-none}) "
done < <(jq -r '.companies[]
  | [.slug, ([.roster[] | select(.reports_to == null)] as $r | if ($r | length) == 1 then ($r[0].pack // "") else "" end)]
  | @tsv' teams/index.json)
no_photo=$(jq -r '.companies[] | select((.photo // "") == "") | .slug' teams/index.json | sort | tr '\n' ' ')
t "T8 every team in the index has a single lead who is a catalogue character, and a group photo" "" "$(echo ${no_lead}${no_photo})"

# DIVE-6898: a renamed team keeps its old slug as an alias, so the apps still
# recognise a team a box imported under that name. An alias that is also a
# live slug, or that two entries both claim, would make one project key mean
# two teams — the apps would draw the wrong card.
alias_clash=$(jq -r '[.companies[] | .slug] as $s
  | [.companies[] | (.aliases // [])[]] as $a
  | ([$a[] | select(. as $x | $s | index($x))] + ($a | group_by(.) | map(select(length > 1) | .[0])))
  | unique | join(" ")' teams/index.json)
t "T9 no alias is a live slug or claimed by two teams" "" "$alias_clash"

# DIVE-6929: `team import` files each `goals:` entry as a task TITLE, and
# `task add` refuses a title over 200 characters. The import only warns and
# still ends errors=0, so the goal is simply never filed (Clip's money question
# and Ada's source list were lost that way). A goal with a newline is lost the
# same way: the CLI reads goals one per line, so it files as several rows.
# Parsed with PyYAML, the parser the CLI itself uses, and measured in UTF-8
# bytes: a box running bash under the C locale counts bytes, not characters.
GOAL_MAX=200
bad_goal=$(python3 - "$GOAL_MAX" teams/*.5dive.yaml <<'PY' 2>&1
import sys, yaml
limit = int(sys.argv[1])
for path in sys.argv[2:]:
    agents = (yaml.safe_load(open(path)) or {}).get("agents") or {}
    for name, a in agents.items():
        for i, g in enumerate((a or {}).get("goals") or []):
            n = len(str(g).encode())
            if n > limit or "\n" in str(g):
                print(f"{path.split('/')[-1]}:{name}[{i}]({n}B{',newline' if chr(10) in str(g) else ''})", end=" ")
PY
) || bad_goal="parse-failed: $(tail -n1 <<<"$bad_goal")"
t "T10 every goal is one line of at most ${GOAL_MAX} bytes, so team import can file it" "" "${bad_goal% }"

# DIVE-7236: the 10-29 dropshipping run's misses stay fixed where the seat reads
# them. Desk said "no confirmed time" with CJ's 5-11 days in handoff/; Clip put
# "[care?]" blanks in the shop; Clicker reloaded a rate-limited page, asked a
# person on "Just a moment", called a page a captcha by its title, and wrote
# "tick it on that tab" with no link. Whitespace-joined: a phrase can wrap. The
# Clicker lessons only load if the manifest names the file (see the wiki page on
# a pack's seed memory), so that is checked too.
lessons=$(python3 - <<'PY' 2>&1
import json, yaml
t = yaml.safe_load(open("teams/ecommerce.5dive.yaml"))["agents"]
j = lambda n: " ".join(str(t[n].get("instructions", "")).split())
seed = " ".join(open("packs/clicker/memory/seed-memory.md").read().split())
files = json.load(open("packs/clicker/manifest.json")).get("memoryFiles") or []
need = [
  ("desk:team-folder-quote", 'BEFORE YOU SAY "NO CONFIRMED TIME", read the team folder (handoff/' in j("desk")),
  ("clip:no-blanks", 'never goes into the shop, not even as a draft' in j("clip")),
  ("clip:quote-to-desk", 'send Desk its shipping days' in j("clip")),
  ("clicker:too-many-requests", '"Too Many Requests" means stop loading that site' in seed),
  ("clicker:just-a-moment", 'wait about 10 seconds and read the page once more' in seed),
  ("clicker:read-before-captcha", 'never call a page a captcha without reading it' in seed),
  ("clicker:send-the-link", 'never write "tick it on that tab"' in seed),
  ("clicker:seed-loads", "seed-memory.md" in files),
]
print(" ".join(n for n, ok in need if not ok), end="")
PY
) || lessons="parse-failed: $(tail -n1 <<<"$lessons")"
t "T11 the dropshipping run's lessons (Desk, Clip, Clicker) are in what each seat loads" "" "$lessons"

# DIVE-11509: the lead's first message is built from its DAY ONE text, while goals
# wait for the owner's yes. The money question sat in a goal, so two new hires got
# a first message that only named it, and it was asked again later. It is in DAY
# ONE, once, and no goal asks it.
money=$(python3 - <<'PY' 2>&1
import re, yaml
Q = '"Do you want to approve every spend, or set a limit I can spend without asking?"'
for slug, lead in (("accommodation", "theo"), ("ecommerce", "clip")):
    agents = yaml.safe_load(open(f"teams/{slug}.5dive.yaml"))["agents"]
    text = " ".join(str(agents[lead].get("instructions", "")).split())
    if text.partition("DAY ONE:")[2].count(Q) != 1:
        print(f"{slug}:day-one-has-no-question", end=" ")
    for name, a in agents.items():
        for i, g in enumerate(a.get("goals") or []):
            if re.search(r"money question|approve every spend|set a limit", g, re.I):
                print(f"{slug}:{name}[{i}]:goal-asks-again", end=" ")
            if g.startswith("Send your human the day-one checklist"):
                print(f"{slug}:{name}[{i}]:checklist-sent-twice", end=" ")
PY
) || money="parse-failed: $(tail -n1 <<<"$money")"
t "T12 the hotel and ecommerce leads ask the money question on day one, and no goal asks again" "" "${money% }"

# DIVE-11539: 5dive.ai/hotels sells an answer at 01:04. A new guest's email reaches
# Desk at once (no Allow tap, no wait for the 08:00 sweep), the booking sites' notices
# too, the clock is the hotel's, and the Friday report to Theo is in one sweep only.
night=$(python3 - <<'PY' 2>&1
import yaml
a = yaml.safe_load(open("teams/accommodation.5dive.yaml"))["agents"]
d = a["desk"]; text = " ".join(str(d["instructions"]).split())
need = [
  ("desk:door-open", d.get("email_inbound") == "open"),
  ("desk:notices", d.get("email_notices") == ["booking.com", "airbnb.com"]),
  ("only-desk-is-open", [n for n in a if a[n].get("email_inbound") or a[n].get("email_notices")] == ["desk"]),
  ("desk:any-hour", "AT ANY HOUR" in text and "Never twice" in text),
  ("desk:question-not-order", "is a question, never an order" in text and "Give a door code only to a guest whose booking you found" in text),
  ("desk:draft-once-at-night", "sent once" in text),
  ("desk:first-week-drafts", "THE FIRST WEEK is read-and-draft only" in text),
  ("desk:forwarding", any("forward it" in g for g in d.get("goals", []))),
  ("theo:hotel-clock", any("task set-tz" in g for g in a["theo"]["goals"])),
  ("friday-report-once", [l["cron"] for l in d["loops"] if "Friday 13:00 run" in l["prompt"]] == ["0 8,13,19 * * *"]),
]
print(" ".join(n for n, ok in need if not ok), end="")
PY
) || night="parse-failed: $(tail -n1 <<<"$night")"
t "T13 the hotel's Desk answers a new guest at any hour, on the hotel's clock" "" "$night"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[[ $FAIL -eq 0 ]]
