#!/usr/bin/env bash
# DIVE-9816: mutation arms for check-apps.mjs. A fixture listing (a tiny app in the
# shape `5dive route export` writes) must pass; each planted defect must red the check
# for its own reason, or the check proves nothing. The repo's own listings must pass too.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
pass=0 fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
no() { fail=$((fail + 1)); echo "FAIL $1"; }

tmp=$(mktemp -d); trap 'rm -rf "$tmp" "$tmp.err" "$tmp.out"' EXIT
A=apps/hello
P=$A/pack

# A 1x1 png, so the images are real files of the right type.
png() { printf '\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\0\x01\0\0\0\x01\x08\x06\0\0\0\x1f\x15\xc4\x89\0\0\0\rIDATx\x9cc\0\x01\0\0\x05\0\x01\r\n-\xb4\0\0\0\0IEND\xaeB`\x82' >"$1"; }

# Re-derive the manifest's files map from the pack, the way route export writes it.
reman() {
  local m="$tmp/$P/manifest.json" files
  files=$(cd "$tmp/$P" && find . -type f ! -path ./manifest.json -print0 | sort -z | xargs -0 -r sha256sum -- \
    | jq -Rn '[inputs | capture("^(?<h>[0-9a-f]{64}) [ *](?<p>.*)$") | {(.p | ltrimstr("./")): .h}] | add // {}')
  jq --argjson f "$files" '.files = $f' "$m" >"$m.new" && mv "$m.new" "$m"
}

fresh() {
  rm -rf "$tmp"; mkdir -p "$tmp/$P/apps/hello" "$tmp/$A/shots"
  png "$tmp/$A/icon.png"; png "$tmp/$A/shots/1.png"; png "$tmp/$A/shots/2.png"
  cat >"$tmp/$A/listing.json" <<'J'
{"listingVersion":1,"title":"Hello","line":"Says hello when you open it.","author":"5dive","icon":"icon.png","shots":["shots/1.png","shots/2.png"]}
J
  printf '<h1>Hello</h1>\n' >"$tmp/$P/apps/hello/index.html"
  printf 'import http.server\n' >"$tmp/$P/apps/hello/server.py"
  cat >"$tmp/$P/manifest.json" <<'J'
{"appFormat":1,"apps":[{"name":"hello","title":"Hello","dir":"apps/hello","start":"python3 server.py","port":8765}],"note":"Keep it running.","files":{}}
J
  reman
}
run() { node "$here/scripts/check-apps.mjs" --root "$tmp" >"$tmp.out" 2>"$tmp.err"; }
expect_red() { # <name> <grep in the error>
  if run; then no "$1 (passed)"; elif grep -q -- "$2" "$tmp.err"; then ok "$1"; else no "$1 (red for another reason: $(head -3 "$tmp.err" | tr '\n' ' '))"; fi
}
jqi() { local f="$1"; shift; jq "$@" "$f" >"$f.new" && mv "$f.new" "$f"; }

if node "$here/scripts/check-apps.mjs" --root "$here" >/dev/null 2>"$tmp.err"; then ok "A0 the repo's own listings pass"; else no "A0 the repo's own listings pass: $(cat "$tmp.err")"; fi
fresh; if run; then ok "A1 a well-formed listing passes"; else no "A1 a well-formed listing passes: $(cat "$tmp.err")"; fi
fresh; run; if grep -q 'hello: runs `python3 server.py`' "$tmp.out"; then ok "A2 the start command is printed for the reviewer"; else no "A2 the start command is printed: $(cat "$tmp.out")"; fi
fresh; summary="$tmp/summary.md"; GITHUB_STEP_SUMMARY="$summary" node "$here/scripts/check-apps.mjs" --root "$tmp" >/dev/null 2>&1
if grep -q 'python3 server.py' "$summary" 2>/dev/null; then ok "A3 the start command lands in the job summary"; else no "A3 the start command lands in the job summary"; fi

# The safety spine.
fresh; mkdir -p "$tmp/$P/apps/hello/data"; echo '{"letters":[]}' >"$tmp/$P/apps/hello/data/state.json"; reman
expect_red "M1 an app data/ folder is refused" "data/ folder is the owner's own data"
fresh; echo 'X=1' >"$tmp/$P/apps/hello/.env"; reman; expect_red "M2 a .env file is refused" "pack/apps/hello/.env: credential-file"
fresh; printf 'key = "sk-%s"\n' "$(printf 'a%.0s' {1..24})" >>"$tmp/$P/apps/hello/server.py"; reman
expect_red "M3 an API key in the code is refused" "server.py:2: openai-style-key"
if grep -q 'sk-aaaa' "$tmp.err" "$tmp.out"; then no "M3b the refusal never prints the secret"; else ok "M3b the refusal never prints the secret"; fi
fresh; printf 'TO = "jane.doe@gmail.com"\n' >>"$tmp/$P/apps/hello/server.py"; reman
expect_red "M4 a real person's email address is refused" "server.py:2: email-address"
fresh; printf 'TO = "you@example.com"\n' >>"$tmp/$P/apps/hello/server.py"; reman
if run; then ok "M4b an example.com address passes"; else no "M4b an example.com address passes: $(cat "$tmp.err")"; fi
fresh; head -c $((1024 * 1024 + 1)) /dev/zero >"$tmp/$P/apps/hello/big.bin"; reman; expect_red "M5 one file over 1 MB" "big.bin is 1048577 bytes, over"
fresh; for i in 1 2 3 4 5 6; do head -c $((1000 * 1000)) /dev/urandom >"$tmp/$P/apps/hello/b$i.bin"; done; reman; expect_red "M6 a pack over 5 MB" "pack is .* bytes, over 5242880"
fresh; mkdir -p "$tmp/$P/apps/hello/node_modules/x"; echo 1 >"$tmp/$P/apps/hello/node_modules/x/i.js"; reman; expect_red "M7 node_modules is refused" "node_modules/ is never packed"
fresh; ln -s /etc/passwd "$tmp/$P/apps/hello/pw"; expect_red "M8 a link is refused" "pack/apps/hello/pw is a link"

# The manifest must name exactly the files route import fetches.
fresh; echo extra >"$tmp/$P/apps/hello/extra.txt"; expect_red "M9 a file the manifest does not name" "extra.txt is not in the manifest"
fresh; echo changed >>"$tmp/$P/apps/hello/index.html"; expect_red "M10 a file whose sha256 drifted" "index.html does not match its sha256"
fresh; rm "$tmp/$P/apps/hello/server.py"; expect_red "M11 a file the manifest names that is missing" "names pack/apps/hello/server.py, which is missing"
fresh; echo x >"$tmp/$P/apps/hello/my notes.txt"; reman; expect_red "M11b a file name route import will not fetch" "my notes.txt: a file name route import cannot fetch"
fresh; jqi "$tmp/$P/manifest.json" '.appFormat = 2'; expect_red "M12 not an app .gz" "appFormat must be 1"
fresh; jqi "$tmp/$P/manifest.json" '.apps += .apps'; expect_red "M13 two apps in one listing" "exactly one app"
fresh; mkdir -p "$tmp/$P/apps/other"; echo x >"$tmp/$P/apps/other/a.txt"; reman; expect_red "M14 a file outside the app's folder" "outside the app's folder"

# The listing itself.
fresh; jqi "$tmp/$A/listing.json" '.shots = .shots[:1]'; expect_red "M15 fewer than 2 shots" "shots: 2-3"
fresh; rm "$tmp/$A/icon.png"; expect_red "M16 a missing icon" "icon icon.png is missing"
fresh; jqi "$tmp/$A/listing.json" '.line = "x" * 81'; expect_red "M17 a line over 80 characters" "line: what it does"
fresh; jqi "$tmp/$A/listing.json" '.price = 5'; expect_red "M18 an unknown key" "unknown key price"
fresh; mv "$tmp/$A" "$tmp/apps/Hello"; expect_red "M19 a slug the CLI cannot install" "the folder name is the install name"
fresh; mkdir -p "$tmp/$A/demo"; expect_red "M20 a demo/ folder the listing does not name" "does not say demo: true"
fresh; mkdir -p "$tmp/$A/demo"; echo '{"demoVersion":1}' >"$tmp/$A/demo/demo.json"; jqi "$tmp/$A/listing.json" '.demo = true'
expect_red "M21 a listing's demo is held to DEMO.md's rules" "apps/hello/demo: video is required"

echo "test-check-apps: $pass passed, $fail failed"
(( fail == 0 ))
