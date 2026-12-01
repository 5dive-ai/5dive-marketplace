#!/usr/bin/env bash
# DIVE-9724: mutation arms for check-demos.mjs. Each planted defect must red the
# check, and the untouched copy must pass, or the check proves nothing.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
pass=0 fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
no() { fail=$((fail + 1)); echo "FAIL $1"; }

fresh() {
  rm -rf "$tmp"; mkdir -p "$tmp/teams" "$tmp/packs"
  cp "$here/teams/index.json" "$tmp/teams/index.json"
  cp -R "$here/teams/demos" "$tmp/teams/demos"
}
run() { node "$here/scripts/check-demos.mjs" --root "$tmp" >/dev/null 2>"$tmp.err"; }
expect_red() { # <name> <grep in the error>
  if run; then no "$1 (passed)"; elif grep -q -- "$2" "$tmp.err"; then ok "$1"; else no "$1 (red for another reason: $(head -3 "$tmp.err" | tr '\n' ' '))"; fi
}
jqi() { local f="$1"; shift; jq "$@" "$f" >"$f.new" && mv "$f.new" "$f"; }

tmp=$(mktemp -d); trap 'rm -rf "$tmp" "$tmp.err"' EXIT
D=teams/demos/ecommerce

fresh; if run; then ok "A0 the repo's own demos pass"; else no "A0 the repo's own demos pass: $(cat "$tmp.err")"; fi

fresh; rm "$tmp/$D/ad.jpg"; expect_red "M1 a named screen that is missing" "screen ad.jpg is missing"
fresh; jqi "$tmp/$D/demo.json" '.examples = .examples[:2]'; expect_red "M2 fewer than 3 examples" "examples: 3-6"
fresh; jqi "$tmp/$D/demo.json" '.examples += .examples[:2]'; expect_red "M3 more than 6 examples" "examples: 3-6"
fresh; jqi "$tmp/$D/demo.json" '.video.seconds = 120'; expect_red "M4 a video over 90 s" "video.seconds must be"
fresh; cp "$tmp/$D/ad.jpg" "$tmp/$D/stray.jpg"; expect_red "M5 a file demo.json does not name" "stray.jpg is not named"
fresh; jqi "$tmp/teams/index.json" '(.companies[] | select(.slug == "ecommerce")) |= del(.demo)'; expect_red "M6 a team demo no index entry names" "no team in teams/index.json names"
fresh; jqi "$tmp/teams/index.json" '(.companies[] | select(.slug == "startup")) += {demo: "teams/demos/startup/demo.json"}'; expect_red "M7 an index demo that does not exist" "does not exist"
fresh; jqi "$tmp/$D/demo.json" '.video.src = "../../photos/startup.webp"'; expect_red "M8 a path out of the folder" "plain file name"
fresh; jqi "$tmp/$D/demo.json" '.examples[0].ask = ""'; expect_red "M9 an example with no ask" "examples\[0\].ask"
fresh; jqi "$tmp/$D/demo.json" '.video.chapters[1].at = 0'; expect_red "M10 chapters out of order" "must rise"
# M11: a video whose moov sits after mdat (not faststart) would show a blank box until fully loaded.
fresh; printf '\0\0\0\x18ftypisom\0\0\0\0isomiso2\0\0\0\x08mdat\0\0\0\x08moov' >"$tmp/$D/video.mp4"; expect_red "M11 an mp4 that is not faststart" "not faststart"
# M12: an agent pack's own demo folder is checked too.
fresh; mkdir -p "$tmp/packs/zed/demo"; echo '{"demoVersion":1}' >"$tmp/packs/zed/demo/demo.json"; expect_red "M12 a broken agent-pack demo" "packs/zed/demo: video is required"

echo "test-check-demos: $pass passed, $fail failed"
(( fail == 0 ))
