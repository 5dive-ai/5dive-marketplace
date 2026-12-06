#!/usr/bin/env bash
# Phone-width screenshot of a site page, and a check that it really IS phone width (a shot once came back desktop-wide
# and was taken for the phone look, 12.2026). Fails (exit 1) when the picture is wider than it is tall or wider than 1200 px.
# phone-shot.sh <url> [out.png]      (default out: /tmp/phone-<page>.png); then LOOK at the picture.
set -u
url=${1:-}; [ -n "$url" ] || { sed -n '4p' "$0"; exit 2; }
p=$(basename "${url%%[?#]*}"); p=${p%.html}; out=${2:-/tmp/phone-${p:-index}.png}
5dive browser shot "$url" --out="$out" --size=390x900 >/dev/null 2>&1 \
  || 5dive browser shot "$url" "$url" --out="$out" --size=390x900 >/dev/null 2>&1 \
  || { echo "phone-shot: 5dive browser shot failed for $url (try: 5dive browser snapshot $url, open page.png)"; exit 1; }
[ -s "$out" ] || { echo "phone-shot: no picture at $out"; exit 1; }
read -r w h < <(identify -format '%w %h\n' "$out" 2>/dev/null | head -1)
[ -n "${w:-}" ] || { echo "phone-shot: $out is not a picture"; exit 1; }
if [ "$w" -gt "$h" ] || [ "$w" -gt 1200 ]; then echo "phone-shot: NOT phone width (${w}x${h}): retake it, never judge the phone look from it: $out"; exit 1; fi
echo "$out (${w}x${h}): phone width, now look at it"
