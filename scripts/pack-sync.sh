#!/usr/bin/env bash
# pack-sync.sh — bring a listed pack up to date from its ORIGINAL, the source
# agent's own box, as ONE pull request (DIVE-9871).
#
# A listed pack has one original: the agent's own box (wiki:
# a-listed-pack-has-one-original-and-it-is-the-agents-own-box). The copy in
# packs/<slug> is downstream. This script reads the source tarball named in
# the sources config, and when it changed:
#
#   1. unpacks it into packs/<slug>, byte for byte, KEEPING our listing layer:
#      persona.yaml (signed with our key) and the voice samples; the card's
#      Skills line and index.json's computed fields are rebuilt by our own
#      build-cards / build-index, never hand-copied;
#   2. REFUSES when packs/<slug> on main holds a change made on our side since
#      the last sync that the new tarball does not carry: it opens no PR and
#      lists those files, to be sent back to the source agent first;
#   3. runs the marketplace checks and the CLI's secret tripwire over every
#      file of the candidate pack and the PR body. This repo is PUBLIC, so a
#      push is publication: on any secret hit or any red check it pushes
#      nothing, opens nothing, and reports file:line + rule only;
#   4. otherwise opens or updates ONE PR, branch pack-sync/<slug>, with the
#      old -> new sha and the agent's change notes.
#
# It never merges. The PR goes through the normal grade and merge.
#
# Usage:
#   scripts/pack-sync.sh <slug> [--tarball=<file>] [--force] [--no-push]
#                               [--main-ref=<ref>] [--notify=<agent>]
#
#   --tarball=<file>   use a local tarball instead of fetching the source
#   --force            ignore the last-run cache
#   --no-push          build and check the branch locally, print the PR body,
#                      push nothing and open nothing
#   --main-ref=<ref>   compare against this ref instead of origin/main
#   --notify=<agent>   send the outcome to this agent (5dive agent send)
#
# Exit: 0 nothing to do, or a PR was opened/updated (or built with --no-push);
#       3 refused (marketplace-only changes the tarball lacks);
#       4 blocked (a secret in the pack or PR body, or a red check: nothing
#         pushed; fix it at the source, a rebuilt tarball runs again);
#       2 usage/config; 1 any other failure.
#
# The sources config is a JSON file OUTSIDE this public repo (it names servers
# and home paths): $PACK_SYNC_CONFIG, default ~/.config/pack-sync/sources.json:
#   { "<slug>": { "host": "<ssh destination>", "path": "<tarball on it>",
#                 "notes": "<optional notes file on it>",
#                 "baseline": "<commit whose packs/<slug> last matched the
#                              source; read only until the first sync lands>" } }
#
# Environment (all optional):
#   PACK_SYNC_CONFIG  the sources config     (default ~/.config/pack-sync/sources.json)
#   PACK_SYNC_CACHE   last-run cache dir     (default ~/.cache/pack-sync)
#   PACK_SYNC_GH      GitHub CLI command     (default "gh")
#   PACK_SYNC_SSH     ssh command            (default "ssh -o BatchMode=yes -o ConnectTimeout=20")
#   PACK_SYNC_CHECKS  replaces the check list: one shell command per line,
#                     run in the candidate tree (tests use this)
#   PACK_SYNC_REMOTE  git remote name        (default origin)
#
# The source is read over ssh, so this runs where the source box's key lives
# (agent-main, hourly from its crontab).

set -uo pipefail

die() { echo "pack-sync: $*" >&2; exit "${2:-1}"; }
say() { echo "pack-sync: $*" >&2; }

SLUG="" TARBALL="" FORCE=0 NOPUSH=0 MAIN_REF="" NOTIFY=""
for a in "$@"; do
  case "$a" in
    --tarball=*) TARBALL="${a#*=}" ;;
    --force) FORCE=1 ;;
    --no-push) NOPUSH=1 ;;
    --main-ref=*) MAIN_REF="${a#*=}" ;;
    --notify=*) NOTIFY="${a#*=}" ;;
    -h|--help) sed -n '2,60p' "$0"; exit 0 ;;
    -*) die "unknown flag: $a" 2 ;;
    *) [[ -z "$SLUG" ]] || die "one slug only" 2; SLUG="$a" ;;
  esac
done
[[ "$SLUG" =~ ^[a-z0-9][a-z0-9._-]*$ ]] || die "usage: pack-sync.sh <slug> [flags] (see --help)" 2
for t in git jq tar sha256sum node; do command -v "$t" >/dev/null || die "needs $t" 2; done

REPO=$(cd "$(dirname "$0")/.." && pwd)
REMOTE="${PACK_SYNC_REMOTE:-origin}"
CONFIG="${PACK_SYNC_CONFIG:-$HOME/.config/pack-sync/sources.json}"
STATE_REL="pack-sync/$SLUG.json"
PACK_REL="packs/$SLUG"
BRANCH="pack-sync/$SLUG"
CACHE="${PACK_SYNC_CACHE:-$HOME/.cache/pack-sync}"
GH="${PACK_SYNC_GH:-gh}"
SSH="${PACK_SYNC_SSH:-ssh -o BatchMode=yes -o ConnectTimeout=20}"
# The listing layer: files in packs/<slug> that are OURS, never the source's.
# A path is listing layer when it matches one of these (bash glob, relative to
# the pack dir). card.md is NOT here: it is the source's text, and only its
# Skills line is ours, which build-cards rewrites after every unpack.
LISTING_GLOBS=("persona.yaml" "voice-sample*.mp3" "voice-sample*.json")

is_listing() {
  local p="$1" g
  for g in "${LISTING_GLOBS[@]}"; do
    # shellcheck disable=SC2053
    [[ "$p" == $g ]] && return 0
  done
  return 1
}

notify() {  # notify <text>  — to --notify's agent, and always to stdout
  printf '%s\n' "$1"
  [[ -n "$NOTIFY" ]] || return 0
  printf '%s\n' "$1" | 5dive agent send "$NOTIFY" --message-file=- >/dev/null 2>&1 \
    || say "could not notify $NOTIFY (the outcome is printed above)"
}

# ---- config ---------------------------------------------------------------
[[ -f "$CONFIG" ]] || die "no $CONFIG" 2
entry=$(jq -ce --arg s "$SLUG" '.[$s] // empty' "$CONFIG") || die "$CONFIG has no entry '$SLUG'" 2
HOST=$(jq -r '.host // ""' <<<"$entry")
SRC_PATH=$(jq -r '.path // ""' <<<"$entry")
NOTES_PATH=$(jq -r '.notes // ""' <<<"$entry")
BASELINE=$(jq -r '.baseline // ""' <<<"$entry")
SOURCE_DESC="$HOST:$SRC_PATH"
if [[ -z "$TARBALL" ]]; then
  [[ -n "$HOST" && -n "$SRC_PATH" ]] || die "$CONFIG '$SLUG' needs host and path" 2
fi

# ---- 1. the source's sha, and the last-run cache ----------------------------
if [[ -n "$TARBALL" ]]; then
  [[ -f "$TARBALL" ]] || die "no tarball $TARBALL" 2
  NEW_SHA=$(sha256sum "$TARBALL" | cut -d' ' -f1)
  SOURCE_DESC="$TARBALL"
else
  # shellcheck disable=SC2086
  NEW_SHA=$($SSH "$HOST" "sha256sum $(printf %q "$SRC_PATH")" </dev/null 2>/dev/null | cut -d' ' -f1)
fi
[[ "$NEW_SHA" =~ ^[0-9a-f]{64}$ ]] || die "could not read the sha256 of $SOURCE_DESC"
mkdir -p "$CACHE" || die "cannot create $CACHE"
LAST_RUN="$CACHE/$SLUG.last"
if (( ! FORCE )) && [[ -f "$LAST_RUN" ]] && [[ "$(cut -d' ' -f1 "$LAST_RUN")" == "$NEW_SHA" ]]; then
  say "$SLUG: source unchanged since the last run (${NEW_SHA:0:12}), nothing to do"
  exit 0
fi
mark_run() { printf '%s %s %s\n' "$NEW_SHA" "$1" "$(date -u +%FT%TZ)" > "$LAST_RUN"; }

# ---- 2. where main and the open PR stand -------------------------------------
cd "$REPO" || die "cannot cd $REPO"
git fetch -q "$REMOTE" || die "git fetch $REMOTE failed"
MAIN="${MAIN_REF:-$REMOTE/main}"
git rev-parse -q --verify "$MAIN^{commit}" >/dev/null || die "no ref $MAIN"
synced_sha() { git show "$1:$STATE_REL" 2>/dev/null | jq -r '.sha256 // ""' 2>/dev/null; }
OLD_SHA=$(synced_sha "$MAIN")
if [[ "$OLD_SHA" == "$NEW_SHA" ]]; then
  say "$SLUG: main already carries ${NEW_SHA:0:12}, nothing to do"
  mark_run in-sync; exit 0
fi
PR_HAS=""
# Ask the remote, not a remote-tracking ref: a sync branch deleted with its PR
# closed unmerged must not read as "already carries it" forever.
if git ls-remote --exit-code --heads "$REMOTE" "$BRANCH" >/dev/null 2>&1 \
   && git fetch -q "$REMOTE" "+refs/heads/$BRANCH:refs/remotes/$REMOTE/$BRANCH" 2>/dev/null; then
  PR_HAS=$(synced_sha "$REMOTE/$BRANCH")
fi
if [[ "$PR_HAS" == "$NEW_SHA" ]] && (( ! FORCE )); then
  say "$SLUG: branch $BRANCH already carries ${NEW_SHA:0:12}, nothing to do"
  mark_run on-branch; exit 0
fi

# The base: the commit the last sync landed in. Every change to packs/<slug>
# between it and main was made on OUR side and must already be in the source.
BASE=$(git log -1 --format=%H "$MAIN" -- "$STATE_REL")
if [[ -z "$BASE" ]]; then
  [[ -n "$BASELINE" ]] || die "$SLUG has never synced and $CONFIG gives no baseline: set .baseline to the commit whose packs/$SLUG last matched the source" 2
  BASE="$BASELINE"
fi
if ! git cat-file -e "$BASE^{commit}" 2>/dev/null; then
  git fetch -q "$REMOTE" "$BASE" 2>/dev/null || true
  git cat-file -e "$BASE^{commit}" 2>/dev/null || die "base commit $BASE not found"
fi

# ---- 3. fetch and unpack the tarball safely -----------------------------------
WORK=$(mktemp -d "${TMPDIR:-/tmp}/pack-sync.$SLUG.XXXXXX") || die "mktemp failed"
WT="$WORK/tree"
cleanup() { git -C "$REPO" worktree remove --force "$WT" >/dev/null 2>&1; rm -rf "$WORK"; }
trap cleanup EXIT

TGZ="$WORK/src.tar.gz"
if [[ -n "$TARBALL" ]]; then
  cp "$TARBALL" "$TGZ" || die "copy failed"
else
  # shellcheck disable=SC2086
  $SSH "$HOST" "cat $(printf %q "$SRC_PATH")" </dev/null > "$TGZ" 2>/dev/null || die "could not fetch $SOURCE_DESC"
fi
got=$(sha256sum "$TGZ" | cut -d' ' -f1)
[[ "$got" == "$NEW_SHA" ]] || die "tarball changed while fetching (${got:0:12} != ${NEW_SHA:0:12}); next run will retry"

# Refuse anything but plain files and dirs inside the archive.
listing=$(tar -tzvf "$TGZ" 2>/dev/null) || die "not a readable .tar.gz: $SOURCE_DESC"
if grep -qvE '^[-d]' <<<"$listing"; then die "tarball holds a link or device entry; refusing"; fi
if tar -tzf "$TGZ" | grep -qE '(^/|(^|/)\.\.(/|$))'; then die "tarball holds an absolute or .. path; refusing"; fi
SRC="$WORK/src"; mkdir -p "$SRC"
tar -xzf "$TGZ" -C "$SRC" --no-same-owner --no-same-permissions || die "unpack failed"
# A tarball is either the pack at its root (pack export: ./manifest.json) or
# one folder holding it.
if [[ ! -f "$SRC/manifest.json" ]]; then
  mapfile -t top < <(find "$SRC" -mindepth 1 -maxdepth 1)
  if (( ${#top[@]} == 1 )) && [[ -f "${top[0]}/manifest.json" ]]; then SRC="${top[0]}"
  else die "no manifest.json at the tarball root or in its one folder"; fi
fi

# ---- 4. the candidate tree: main + the new pack + our listing layer ----------
git worktree add -q --detach "$WT" "$MAIN" || die "worktree add failed"
[[ -e "$REPO/node_modules" && ! -e "$WT/node_modules" ]] && ln -s "$REPO/node_modules" "$WT/node_modules"
DST="$WT/$PACK_REL"
KEEP="$WORK/keep"; mkdir -p "$KEEP"
if [[ -d "$DST" ]]; then
  ( cd "$DST" && for f in *; do [[ -f "$f" ]] && is_listing "$f" && cp -p "$f" "$KEEP/"; done ) 2>/dev/null
fi
rm -rf "$DST"; mkdir -p "$DST"
cp -R "$SRC/." "$DST/" || die "copy into $PACK_REL failed"
# The source's own copies of listing files never win: ours replace them, and a
# listing file we do not hold is not taken from the source either.
( cd "$DST" && for f in *; do [[ -f "$f" ]] && is_listing "$f" && rm -f "$f"; done ) 2>/dev/null
cp -pR "$KEEP/." "$DST/" || die "restoring the listing layer failed"
# The source may edit its own persona; ours is signed and stays. Remember the
# source's persona sha in the state file, and say so in the PR when it moves.
SRC_PERSONA_SHA=""
[[ -f "$SRC/persona.yaml" ]] && SRC_PERSONA_SHA=$(sha256sum "$SRC/persona.yaml" | cut -d' ' -f1)
OLD_PERSONA_SHA=$(git show "$MAIN:$STATE_REL" 2>/dev/null | jq -r '.source_persona_sha256 // ""' 2>/dev/null)
SRC_PERSONA_CHANGED=""
[[ -n "$OLD_PERSONA_SHA" && "$OLD_PERSONA_SHA" != "$SRC_PERSONA_SHA" ]] && SRC_PERSONA_CHANGED=1
( cd "$WT" && node scripts/build-cards.mjs >/dev/null 2>&1 ) || say "build-cards did not run cleanly (the check below says why)"
( cd "$WT" && node scripts/build-index.mjs >/dev/null 2>&1 ) || say "build-index did not run cleanly (the check below says why)"

# ---- 5. refuse to overwrite marketplace-only changes -------------------------
# For every file under packs/<slug> that changed between BASE and main (our
# side), the new tree must CARRY that change: a 3-way merge of our change into
# the new file must leave it as it is. A text file the source merged by hand,
# with its own edits on top, passes; one it never got does not.
is_text() { [[ ! -s "$1" ]] || grep -qI '' "$1"; }
carried() {  # carried <path relative to repo>
  local p="$1" b m n
  b="$WORK/b" m="$WORK/m" n="$WT/$p"
  git cat-file -e "$MAIN:$p" 2>/dev/null || { [[ ! -e "$n" ]]; return; }   # we deleted it
  [[ -f "$n" ]] || return 1                                                 # we have it, source does not
  git show "$MAIN:$p" > "$m"
  cmp -s "$m" "$n" && return 0
  git cat-file -e "$BASE:$p" 2>/dev/null || return 1                        # we added it, source differs
  git show "$BASE:$p" > "$b"
  # Binary: only an identical file carries it.
  if is_text "$m" && is_text "$b" && is_text "$n"; then
    local out="$WORK/merged"
    git merge-file -p "$n" "$b" "$m" > "$out" 2>/dev/null || return 1
    cmp -s "$out" "$n"
  else
    return 1
  fi
}
MISSING=()
while IFS= read -r p; do
  [[ -n "$p" ]] || continue
  rel="${p#"$PACK_REL"/}"
  is_listing "$rel" && continue
  carried "$p" || MISSING+=("$p")
done < <(git diff --no-renames --name-only "$BASE" "$MAIN" -- "$PACK_REL")

if (( ${#MISSING[@]} )); then
  mark_run refused
  msg="pack-sync $SLUG REFUSED: the new source pack (${NEW_SHA:0:12} from $SOURCE_DESC) lacks ${#MISSING[@]} change(s) made on the marketplace side since $(git rev-parse --short "$BASE"). No PR opened. Send these back to the source agent first, then rebuild its pack:"
  for p in "${MISSING[@]}"; do
    msg+=$'\n'"  $p  ($(git log --format='%h %s' -1 "$BASE..$MAIN" -- "$p" 2>/dev/null || true))"
  done
  msg+=$'\n'"The changes, as a patch for the source: git diff $(git rev-parse --short "$BASE") $(git rev-parse --short "$MAIN") -- ${MISSING[*]}"
  notify "$msg"
  exit 3
fi

# ---- 6. state, diff, checks ---------------------------------------------------
mkdir -p "$WT/pack-sync"
# No host or path here: this repo is public.
jq -n --arg s "$NEW_SHA" --arg at "$(date -u +%FT%TZ)" --arg ps "$SRC_PERSONA_SHA" \
  '{sha256: $s, synced_at: $at, source_persona_sha256: $ps}' > "$WT/$STATE_REL"
# Stage only what a sync owns: never node_modules or anything else lying around.
STAGE=("$PACK_REL" "$STATE_REL" index.json)
[[ -e "$WT/apps/index.json" ]] && STAGE+=(apps/index.json)
git -C "$WT" add -A -- "${STAGE[@]}"
if git -C "$WT" diff --cached --quiet -- "$PACK_REL" index.json apps/index.json; then
  mark_run identical
  say "$SLUG: source changed (${NEW_SHA:0:12}) but the pack is already identical on main, no PR"
  exit 0
fi

if [[ -n "${PACK_SYNC_CHECKS:-}" ]]; then
  mapfile -t CHECKS <<<"$PACK_SYNC_CHECKS"
else
  CHECKS=(
    "npm run -s check:index"
    "npm run -s check:skills"
    "npm run -s check:apps"
    "npm run -s check:jobs"
    "npm run -s check:voices"
    "npm run -s check:voice-samples"
    "npm run -s check:demos"
    "node scripts/build-cards.mjs --check"
    "npx --no-install openagent verify $PACK_REL/persona.yaml"
  )
fi
CHECK_LINES="" RED=0 RED_NAMES=()
for c in "${CHECKS[@]}"; do
  [[ -n "$c" ]] || continue
  if (cd "$WT" && bash -c "$c") >/dev/null 2>&1; then CHECK_LINES+="- ✅ \`$c\`"$'\n'
  else RED=$((RED+1)); RED_NAMES+=("$c"); fi
done

# The source agent's change notes: its own notes file if the config names one,
# then the lines added to any changelog in the pack.
NOTES=""
if [[ -n "$NOTES_PATH" && -z "$TARBALL" ]]; then
  # shellcheck disable=SC2086
  NOTES=$($SSH "$HOST" "tail -c 4000 $(printf %q "$NOTES_PATH")" </dev/null 2>/dev/null || true)
fi
while IFS= read -r cl; do
  added=$(git -C "$WT" diff --cached --no-color -U0 "$MAIN" -- "$cl" | grep -E '^\+[^+]' | cut -c2- | head -40)
  [[ -n "$added" ]] && NOTES+=$'\n'"From \`${cl#"$PACK_REL"/}\`:"$'\n'"$added"$'\n'
done < <(git -C "$WT" diff --cached --name-only "$MAIN" -- "$PACK_REL" | grep -iE '(^|/)(changelog|changes|handoff)[^/]*\.md$')

STAT=$(git -C "$WT" diff --cached --stat=100 "$MAIN" | tail -40)
OLD_LABEL="${OLD_SHA:0:12}"; [[ -n "$OLD_LABEL" ]] || OLD_LABEL="none recorded"
TITLE="packs/$SLUG: sync from the original on its own box (${NEW_SHA:0:12})"
BODY_FILE="$WORK/body.md"
{
  echo "Automatic sync of \`packs/$SLUG\` from its original, the agent's own copy on its own server (DIVE-9871, \`scripts/pack-sync.sh\`)."
  echo
  echo "**Source sha256:** \`$OLD_LABEL\` → \`${NEW_SHA:0:12}\` (\`$NEW_SHA\`)"
  echo
  echo "**Kept from the listing layer:** signed \`persona.yaml\`, voice samples, \`index.json\` entry; card Skills line and index computed fields rebuilt."
  [[ -n "$SRC_PERSONA_CHANGED" ]] && echo "**Note:** the source changed its own persona.yaml. Ours stays signed and unchanged; a re-sign is a hand step."
  echo "**Refuse check:** every change on our side since \`$(git rev-parse --short "$BASE")\` is in the new pack."
  echo
  echo "### What the agent changed"
  if [[ -n "$NOTES" ]]; then printf '%s\n' "$NOTES" | head -80; else echo "(no notes in the pack; see the files below)"; fi
  echo
  echo "### Checks (all green, and no secret in the pack: the script pushes nothing otherwise)"
  printf '%s' "$CHECK_LINES"
  echo
  echo "### Files"
  echo '```'; echo "$STAT"; echo '```'
  echo
  echo "Never merged by the script: grade and merge as usual."
} > "$BODY_FILE"

# ---- 7. the publish guard: nothing leaves this box unless all of it is clean --
# The CLI export tripwire's rules (scan-secrets.mjs, shared with check-apps)
# over EVERY file of the candidate pack, not just apps/: the source builds its
# tarball itself, maybe not through the CLI export. And over the PR body, which
# carries the source's own notes. The running copy of the scanner, not the
# candidate tree's: the pack cannot touch it, and a missing scanner is a block.
# Reports are path:line + rule and red check NAMES only, never the matched text
# or a check's output (a refusal must not become its own leak).
SCANNER="$REPO/scripts/scan-secrets.mjs"
HITS=$(cd "$WT" && node "$SCANNER" "$PACK_REL" 2>/dev/null); scan_rc=$?
BHITS=$(cd "$WORK" && node "$SCANNER" body.md 2>/dev/null); bscan_rc=$?
if (( RED || scan_rc || bscan_rc )); then
  mark_run blocked
  msg="pack-sync $SLUG BLOCKED: the new source pack (${NEW_SHA:0:12}) did not pass the publish guard. Nothing pushed, no PR. Fix it at the source agent, then rebuild its pack."
  # Exit 1 WITH hits is a hit; any other non-zero (node could not load the
  # scanner also exits 1, with nothing on stdout) is a scan that did not run.
  if (( scan_rc == 1 )) && [[ -n "$HITS" ]]; then
    msg+=$'\n'"Secrets in the pack (file:line: rule; remove them at the source):"
    while IFS= read -r h; do [[ -n "$h" ]] && msg+=$'\n'"  $h"; done < <(head -50 <<<"$HITS")
  elif (( scan_rc )); then msg+=$'\n'"The secret scan of $PACK_REL could not run (exit $scan_rc): treated as a hit."; fi
  if (( bscan_rc == 1 )) && [[ -n "$BHITS" ]]; then
    msg+=$'\n'"Secrets in the PR body, from the agent's notes or changelog (line: rule):"
    while IFS= read -r h; do [[ -n "$h" ]] && msg+=$'\n'"  PR $h"; done < <(head -20 <<<"$BHITS")
  elif (( bscan_rc )); then msg+=$'\n'"The secret scan of the PR body could not run (exit $bscan_rc): treated as a hit."; fi
  if (( RED )); then
    msg+=$'\n'"$RED red check(s); run them in a checkout with the new pack to see why:"
    for c in "${RED_NAMES[@]}"; do msg+=$'\n'"  $c"; done
  fi
  notify "$msg"
  exit 4
fi

git -C "$WT" -c core.hooksPath=/dev/null commit -q -m "$TITLE" \
  -m "Source sha256 ${OLD_SHA:-none recorded} -> $NEW_SHA." || die "commit failed"

if (( NOPUSH )); then
  git -C "$REPO" branch -f "$BRANCH" "$(git -C "$WT" rev-parse HEAD)" >/dev/null || die "local branch failed"
  mark_run built-local
  say "$SLUG: built local branch $BRANCH ($(git -C "$REPO" rev-parse --short "$BRANCH")), checks green, no secrets; --no-push, nothing pushed"
  cat "$BODY_FILE"
  exit 0
fi

git -C "$WT" push -q --force "$REMOTE" "HEAD:refs/heads/$BRANCH" || die "push of $BRANCH failed"
# shellcheck disable=SC2086
pr=$($GH pr list --head "$BRANCH" --state open --json url --jq '.[0].url' 2>/dev/null || true)
if [[ -n "$pr" ]]; then
  # shellcheck disable=SC2086
  $GH pr edit "$pr" --title "$TITLE" --body-file "$BODY_FILE" >/dev/null || die "PR edit failed"
  verb=updated
else
  # shellcheck disable=SC2086
  pr=$($GH pr create --base main --head "$BRANCH" --title "$TITLE" --body-file "$BODY_FILE") || die "PR create failed"
  verb=opened
fi
mark_run "pr-$verb"
notify "pack-sync $SLUG: $verb $pr ($OLD_LABEL -> ${NEW_SHA:0:12}, checks green, no secrets). Never merged by the script: file it for a grade."
exit 0
