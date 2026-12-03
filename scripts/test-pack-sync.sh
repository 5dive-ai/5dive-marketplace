#!/usr/bin/env bash
# shellcheck disable=SC2034  # variables are read inside check()'s eval
# test-pack-sync.sh — arms for scripts/pack-sync.sh (DIVE-9871), on a throwaway
# git origin in a temp dir. Nothing here touches the network or GitHub: the
# source tarball is local (--tarball) and gh is a stub that logs its calls.
#
#   bash scripts/test-pack-sync.sh
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/test-pack-sync.XXXXXX")
trap 'rm -rf "$T"' EXIT
PASS=0 FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export PACK_SYNC_CACHE="$T/cache"
export PACK_SYNC_CHECKS=$'test -f packs/demo/manifest.json\ntest -f packs/demo/apps/family/style.css'

# gh stub: `pr list` answers from a state file, `pr create` prints a URL.
mkdir -p "$T/bin"
cat > "$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$GH_LOG"
prev=""; for a in "$@"; do [[ "$prev" == --body-file ]] && cat "$a" >> "$GH_LOG.body"; prev="$a"; done
case "$1 $2" in
  "pr list") [[ -f "$GH_LOG.pr" ]] && cat "$GH_LOG.pr"; exit 0 ;;
  "pr create") echo "https://example.invalid/pr/1" | tee "$GH_LOG.pr"; exit 0 ;;
  "pr edit") exit 0 ;;
esac
EOF
chmod +x "$T/bin/gh"
export PACK_SYNC_GH="$T/bin/gh" GH_LOG="$T/gh.log"
: > "$GH_LOG"

# ---- fixture marketplace ------------------------------------------------------
git init -q --bare "$T/origin.git"
git -C "$T/origin.git" symbolic-ref HEAD refs/heads/main
git -C "$T/origin.git" config receive.denyNonFastForwards false   # GitHub lets the sync force its own branch
R="$T/repo"
git init -q -b main "$R"
mkdir -p "$R/scripts" "$R/packs/demo/apps/family" "$R/packs/demo/skills/s1"
cp "$HERE/pack-sync.sh" "$HERE/scan-secrets.mjs" "$R/scripts/"
# Stand-ins for the real builders: build-cards rewrites the card's Skills line
# from the manifest, the way the real one does; build-index is a no-op.
cat > "$R/scripts/build-cards.mjs" <<'EOF'
import { readFileSync, writeFileSync } from "node:fs";
const m = JSON.parse(readFileSync("packs/demo/manifest.json", "utf8"));
const p = "packs/demo/card.md";
writeFileSync(p, readFileSync(p, "utf8").replace(/^\*\*Skills:\*\*.*$/m, "**Skills:** " + m.skills.map(s => "`" + s + "`").join(" · ")));
EOF
echo 'process.exit(0)' > "$R/scripts/build-index.mjs"
export PACK_SYNC_CONFIG="$T/sources.json"
echo '{"demo":{"host":"nowhere","path":"/x.tgz","baseline":""}}' > "$PACK_SYNC_CONFIG"
echo '{"packs":[{"slug":"demo"}]}' > "$R/index.json"
P="$R/packs/demo"
echo '{"skills":["s1"]}' > "$P/manifest.json"
printf 'line one\nline two\nline three\n' > "$P/CLAUDE.md"
printf '# Demo\n\n**Skills:** `s1`\n\nA demo.\n' > "$P/card.md"
printf 'id: demo\nsignature: OURS-SIGNED\n' > "$P/persona.yaml"
echo '{"voice":"ours"}' > "$P/voice-sample.json"
printf 'a{}\nb{}\nc{}\nd{}\ne{}\n' > "$P/apps/family/style.css"
printf '\x89PNG\x00\x01\x02' > "$P/apps/family/icon.png"
echo 'skill one' > "$P/skills/s1/SKILL.md"
git -C "$R" add -A && git -C "$R" commit -q -m seed
git -C "$R" remote add origin "$T/origin.git"
git -C "$R" push -q origin main
BASE0=$(git -C "$R" rev-parse HEAD)
jq --arg b "$BASE0" '.demo.baseline = $b' "$PACK_SYNC_CONFIG" > "$T/c" && mv "$T/c" "$PACK_SYNC_CONFIG"

# make_src <dir> : the source agent's pack as it stands on main (no listing
# layer, its own unsigned persona), for a test to edit.
make_src() {
  rm -rf "$1"; mkdir -p "$1/demo"
  mkdir -p "$T/arch.$$"; git -C "$R" archive origin/main packs/demo | tar -x -C "$T/arch.$$"
  cp -R "$T/arch.$$/packs/demo/." "$1/demo/"; rm -rf "$T/arch.$$"
  rm -f "$1/demo/voice-sample.json"
  printf 'id: demo\n# the source agent edits this freely\n' > "$1/demo/persona.yaml"
}
tarit() { tar -czf "$2" -C "$1" demo; }        # one top-level folder, like Felix's
run() { (cd "$R" && PATH="$T/bin:$PATH" bash scripts/pack-sync.sh demo "$@") > "$T/out" 2>&1; echo $?; }
gh_calls() { grep -c "pr create\|pr edit" "$GH_LOG"; }
branch_sha() { git -C "$T/origin.git" rev-parse -q --verify refs/heads/pack-sync/demo 2>/dev/null || echo none; }

echo "pack-sync arms"

# A1: a changed source opens one PR whose diff is only the pack change.
S="$T/s1"; make_src "$S"
printf 'line one\nline two CHANGED BY SOURCE\nline three\n' > "$S/demo/CLAUDE.md"
printf 'a{}\nb{}\nc{}\nd{}\ne{}\nf{}\n' > "$S/demo/apps/family/style.css"
mkdir -p "$S/demo/skills/s2" && echo 'skill two' > "$S/demo/skills/s2/SKILL.md"
echo '{"skills":["s1","s2"]}' > "$S/demo/manifest.json"
mkdir -p "$S/demo/skills/s1/references" && printf '# changelog\n- 12-03: added s2\n' > "$S/demo/skills/s1/references/changelog.md"
tarit "$S" "$T/t1.tgz"
rc=$(run --tarball="$T/t1.tgz")
check "A1 exit 0 on a changed source" '[[ $rc == 0 ]]'
check "A1 branch pack-sync/demo pushed" '[[ $(branch_sha) != none ]]'
files=$(git -C "$T/origin.git" diff --name-only main pack-sync/demo | LC_ALL=C sort | tr '\n' ' ')
want="pack-sync/demo.json packs/demo/CLAUDE.md packs/demo/apps/family/style.css packs/demo/card.md packs/demo/manifest.json packs/demo/skills/s1/references/changelog.md packs/demo/skills/s2/SKILL.md "
check "A1 diff is only the pack change + sync record (got: $files)" '[[ "$files" == "$want" ]]'
check "A1 signed persona kept byte for byte" 'git -C "$T/origin.git" show pack-sync/demo:packs/demo/persona.yaml | grep -q OURS-SIGNED'
check "A1 voice sample kept though the source has none" 'git -C "$T/origin.git" cat-file -e pack-sync/demo:packs/demo/voice-sample.json'
check "A1 card Skills line rebuilt from the new manifest" 'git -C "$T/origin.git" show pack-sync/demo:packs/demo/card.md | grep -q "s2"'
check "A1 app change carried" 'git -C "$T/origin.git" show pack-sync/demo:packs/demo/apps/family/style.css | grep -q "f{}"'
check "A1 exactly one PR created" '[[ $(grep -c "pr create" "$GH_LOG") == 1 ]]'
check "A1 PR body has old->new sha and the agent's notes" 'grep -q "added s2" "$GH_LOG.body" && grep -q "none recorded\` → \`$(sha256sum "$T/t1.tgz" | cut -c1-12)" "$GH_LOG.body"'
check "A1 sync record carries no host or path (public repo)" '! git -C "$T/origin.git" show pack-sync/demo:pack-sync/demo.json | grep -qE "nowhere|/x.tgz|tarball"'
check "A1 PR title/body carry no host or path" '[[ -s "$GH_LOG.body" ]] && ! grep -qE "nowhere|t1.tgz" "$GH_LOG" "$GH_LOG.body"'
check "A1 sync record names the new sha" '[[ $(git -C "$T/origin.git" show pack-sync/demo:pack-sync/demo.json | jq -r .sha256) == $(sha256sum "$T/t1.tgz" | cut -c1-64) ]]'

# A2: a second run with no change does nothing.
b1=$(branch_sha); c1=$(gh_calls)
rc=$(run --tarball="$T/t1.tgz")
check "A2 no-change rerun exits 0" '[[ $rc == 0 ]]'
check "A2 says unchanged since last run" 'grep -q "unchanged since the last run" "$T/out"'
check "A2 pushed nothing, no PR call" '[[ $(branch_sha) == "$b1" && $(gh_calls) == "$c1" ]]'
# A3: even with the cache gone, a branch that already carries the sha is left alone.
rm -rf "$PACK_SYNC_CACHE"
rc=$(run --tarball="$T/t1.tgz")
check "A3 cache gone: branch already carries it, nothing done" '[[ $rc == 0 && $(branch_sha) == "$b1" && $(gh_calls) == "$c1" ]] && grep -q "already carries" "$T/out"'

# A3b: the PR was closed unmerged and its branch deleted: the next run rebuilds it.
git -C "$T/origin.git" update-ref -d refs/heads/pack-sync/demo
rm -rf "$PACK_SYNC_CACHE"
rc=$(run --tarball="$T/t1.tgz")
check "A3b branch deleted unmerged: rebuilt and pushed again" '[[ $rc == 0 && $(branch_sha) != none ]]'

# Merge the sync PR (fast-forward main to it), as the grade+merge would.
git -C "$R" fetch -q origin
git -C "$R" push -q origin "origin/pack-sync/demo:refs/heads/main"
git -C "$T/origin.git" update-ref -d refs/heads/pack-sync/demo
: > "$GH_LOG"; rm -f "$GH_LOG.pr"
git -C "$R" fetch -q --prune origin
git -C "$R" reset -q --hard origin/main

# A4: a rebuilt tarball with the same pack content opens nothing.
S="$T/s4"; make_src "$S"; sleep 1; tarit "$S" "$T/t4.tgz"
rc=$(run --tarball="$T/t4.tgz")
check "A4 identical pack under a new sha: exit 0, no PR" '[[ $rc == 0 && $(gh_calls) == 0 && $(branch_sha) == none ]] && grep -q "already identical" "$T/out"'

# A marketplace-side fix on main (we edit the copy directly: the mistake the
# refuse arm exists for), a text file and a binary.
printf 'a{}\nb{ overflow: hidden }\nc{}\nd{}\ne{}\nf{}\n' > "$R/packs/demo/apps/family/style.css"
git -C "$R" commit -qam "family app: overflow fix (marketplace side)"
git -C "$R" push -q origin main
OURFIX=$(git -C "$R" rev-parse --short HEAD)

# A5: the source lacks our fix: REFUSE, no PR, the file is listed.
S="$T/s5"; make_src "$S"
git -C "$R" show "$(git -C "$R" log -1 --format=%H origin/main -- pack-sync/demo.json):packs/demo/apps/family/style.css" > "$S/demo/apps/family/style.css"
printf 'line one\nline two CHANGED AGAIN\nline three\n' > "$S/demo/CLAUDE.md"
tarit "$S" "$T/t5.tgz"
rc=$(run --tarball="$T/t5.tgz")
check "A5 refused with exit 3" '[[ $rc == 3 ]]'
check "A5 lists the marketplace-only file and its commit" 'grep -q "REFUSED" "$T/out" && grep -q "packs/demo/apps/family/style.css" "$T/out" && grep -q "$OURFIX" "$T/out"'
check "A5 does not list files only the source changed" '! grep -q "packs/demo/CLAUDE.md" "$T/out"'
check "A5 pushed nothing, opened nothing" '[[ $(branch_sha) == none && $(gh_calls) == 0 ]]'

# A6: the source merged our fix by hand AND changed the same file more: carried.
S="$T/s6"; make_src "$S"
printf 'a{}\nb{ overflow: hidden }\nc{}\nd{}\ne{ color: red }\nf{}\n' > "$S/demo/apps/family/style.css"
tarit "$S" "$T/t6.tgz"
rc=$(run --tarball="$T/t6.tgz")
check "A6 fix merged by the source plus its own edit: PR opened" '[[ $rc == 0 && $(branch_sha) != none && $(grep -c "pr create" "$GH_LOG") == 1 ]]'
check "A6 the PR carries the source's version" 'git -C "$T/origin.git" show pack-sync/demo:packs/demo/apps/family/style.css | grep -q "color: red"'

# A7: an open sync PR is UPDATED, never a second one.
S="$T/s7"; make_src "$S"
printf 'a{}\nb{ overflow: hidden }\nc{}\nd{}\ne{ color: blue }\nf{}\n' > "$S/demo/apps/family/style.css"
tarit "$S" "$T/t7.tgz"
rc=$(run --tarball="$T/t7.tgz")

check "A7 second source change updates the same PR" '[[ $rc == 0 && $(grep -c "pr create" "$GH_LOG") == 1 && $(grep -c "pr edit" "$GH_LOG") == 1 ]]'
check "A7 branch now carries the newer change" 'git -C "$T/origin.git" show pack-sync/demo:packs/demo/apps/family/style.css | grep -q "color: blue"'

# A8: a binary changed on our side is carried only by an identical file.
printf '\x89PNG\x00\x09\x09' > "$R/packs/demo/apps/family/icon.png"
git -C "$R" commit -qam "icon (marketplace side)" && git -C "$R" push -q origin main
S="$T/s8"; make_src "$S"
printf '\x89PNG\x00\x01\x02' > "$S/demo/apps/family/icon.png"
printf 'a{}\nb{ overflow: hidden }\nc{}\nd{}\ne{}\nf{}\n' > "$S/demo/apps/family/style.css"
tarit "$S" "$T/t8.tgz"
rc=$(run --tarball="$T/t8.tgz")
check "A8 binary marketplace change the source lacks: refused" '[[ $rc == 3 ]] && grep -q "icon.png" "$T/out"'

# A9: a deletion on the source side of a file we edited is refused too.
S="$T/s9"; make_src "$S"
rm "$S/demo/apps/family/style.css"
tarit "$S" "$T/t9.tgz"
rc=$(run --tarball="$T/t9.tgz")
check "A9 source dropped a file we changed: refused" '[[ $rc == 3 ]] && grep -q "style.css" "$T/out"'

# The publish guard (the repo is public, a push is publication). Start from no
# sync branch on origin and an empty gh log, so "no branch, no gh call" is exact.
git -C "$T/origin.git" update-ref -d refs/heads/pack-sync/demo
: > "$GH_LOG"; rm -f "$GH_LOG.pr" "$GH_LOG.body"
KEY="sk-$(printf "a%.0s" {1..20})"   # sk- + 20 a: built here, so no key-shaped literal sits in the repo
# guarded <src dir> : the source carries main's fixes, so only the guard can stop it.
guarded() {
  make_src "$1"
  printf 'line one\nline two GUARD ARM %s\nline three\n' "$(basename "$1")" > "$1/demo/CLAUDE.md"
}
no_publish() { [[ $(branch_sha) == none && ! -s "$GH_LOG" ]]; }

# A13: a credential FILE anywhere in the pack (not just apps/).
S="$T/s13"; guarded "$S"
printf 'API_KEY=%s\n' "$KEY" > "$S/demo/skills/s1/.env"
tarit "$S" "$T/t13.tgz"
rc=$(run --tarball="$T/t13.tgz")
check "A13 skills/s1/.env: blocked, exit 4" '[[ $rc == 4 ]] && grep -q BLOCKED "$T/out"'
check "A13 no branch on origin, no gh call" 'no_publish'
check "A13 names the file and the rule" 'grep -q "packs/demo/skills/s1/.env: credential-file" "$T/out"'
check "A13 output never carries the key" '! grep -q "sk-aaaa" "$T/out"'

# A14: a token line in the pack's instructions.
S="$T/s14"; guarded "$S"
printf 'line one\nAPI_KEY=%s\nline three\n' "$KEY" > "$S/demo/CLAUDE.md"
tarit "$S" "$T/t14.tgz"
rc=$(run --tarball="$T/t14.tgz")
check "A14 CLAUDE.md API_KEY line: blocked, exit 4" '[[ $rc == 4 ]]'
check "A14 no branch on origin, no gh call" 'no_publish'
check "A14 names file:line and the rule" 'grep -q "packs/demo/CLAUDE.md:2: openai-style-key" "$T/out" && grep -q "packs/demo/CLAUDE.md:2: assigned-credential" "$T/out"'
check "A14 output never carries the key" '! grep -q "sk-aaaa" "$T/out"'
# --no-push is held to the same guard: no local branch either.
git -C "$R" branch -q -D pack-sync/demo 2>/dev/null
rc=$(run --tarball="$T/t14.tgz" --force --no-push)
check "A14b --no-push: blocked too, no local branch, no key in output" '[[ $rc == 4 ]] && ! git -C "$R" rev-parse -q --verify refs/heads/pack-sync/demo >/dev/null && ! grep -q "sk-aaaa" "$T/out"'

# A15: a clean pack with a red check publishes nothing.
S="$T/s15"; guarded "$S"
tarit "$S" "$T/t15.tgz"
rc=$(PACK_SYNC_CHECKS=$'test -f packs/demo/manifest.json\ntest -f packs/demo/NOT-THERE' run --tarball="$T/t15.tgz")
check "A15 red check: blocked, exit 4" '[[ $rc == 4 ]]'
check "A15 no branch on origin, no gh call" 'no_publish'
check "A15 names the red check" 'grep -q "1 red check" "$T/out" && grep -q "test -f packs/demo/NOT-THERE" "$T/out"'

# A16: a scanner that cannot run is a block, never a pass (fail closed).
mv "$R/scripts/scan-secrets.mjs" "$T/scan.bak"
rc=$(run --tarball="$T/t15.tgz" --force)
mv "$T/scan.bak" "$R/scripts/scan-secrets.mjs"
check "A16 scanner missing: blocked, exit 4, nothing published" '[[ $rc == 4 ]] && no_publish && grep -q "could not run" "$T/out"'

# A17: the same clean pack with green checks goes through (the guard is not a wall).
rc=$(run --tarball="$T/t15.tgz" --force)
check "A17 clean pack, green checks: PR opened" '[[ $rc == 0 && $(branch_sha) != none && $(grep -c "pr create" "$GH_LOG") == 1 ]]'

# A18: the scanner itself never prints what it matched.
mkdir -p "$T/sc"; printf 'x\ntoken: %s\n' "$KEY" > "$T/sc/notes.md"
out=$(cd "$T" && node "$R/scripts/scan-secrets.mjs" sc 2>&1); src=$?
check "A18 scanner: exit 1, sc/notes.md:2, no key in its output" '[[ $src == 1 ]] && grep -q "sc/notes.md:2: openai-style-key" <<<"$out" && ! grep -q "sk-aaaa" <<<"$out"'
out=$(cd "$T" && node "$R/scripts/scan-secrets.mjs" no-such-dir 2>&1); src=$?
check "A18 scanner: a path it cannot read exits 2" '[[ $src == 2 ]]'

# A10: an unsafe tarball is refused before it is unpacked.
mkdir -p "$T/evil/demo" && echo x > "$T/evil/demo/manifest.json" && ln -s /etc/passwd "$T/evil/demo/link"
tar -czf "$T/t10.tgz" -C "$T/evil" demo
rc=$(run --tarball="$T/t10.tgz")
check "A10 a symlink in the tarball: refused, exit 1" '[[ $rc == 1 ]] && grep -q "link or device" "$T/out"'
tar -czf "$T/t11.tgz" -C "$T/evil" --transform 's,^demo/manifest.json,../escape,' demo/manifest.json 2>/dev/null
rc=$(run --tarball="$T/t11.tgz")
check "A11 a .. path in the tarball: refused, exit 1" '[[ $rc == 1 ]] && grep -qE "\.\. path|no manifest" "$T/out"'

# A12: a never-synced pack with no baseline refuses to guess.
jq '.other = {"host": "x", "path": "/y"}' "$PACK_SYNC_CONFIG" > "$T/c" && cp "$T/c" "$PACK_SYNC_CONFIG"
rc=$( (cd "$R" && PATH="$T/bin:$PATH" bash scripts/pack-sync.sh other --tarball="$T/t6.tgz") > "$T/out" 2>&1; echo $?)
check "A12 no sync record and no baseline: exit 2, says so" '[[ $rc == 2 ]] && grep -q "baseline" "$T/out"'

echo "pack-sync: $PASS pass, $FAIL fail"
(( FAIL == 0 ))
