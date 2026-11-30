#!/usr/bin/env bash
# Renders the Mac App Store listing screenshots (design/logo/store/Mac-{Dark,Light}.png, 2880x1800,
# no alpha) from design/app-store-screenshot.html in demo mode, using headless Edge on a Mac.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
out=$root/design/logo/store
edge=${EDGE:-/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge}
tmp=$(mktemp -d)
python3 -m http.server 8766 --bind 127.0.0.1 --directory "$root" >/dev/null 2>&1 &
server=$!
trap 'kill $server; wait $server 2>/dev/null || true; rm -rf "${tmp:?}"' EXIT
sleep 1

# preferredColorScheme: 0 = dark, 1 = light
for theme in Dark:0 Light:1; do
  "$edge" --headless=new --disable-gpu --hide-scrollbars --no-first-run --user-data-dir="$tmp/profile" \
    --window-size=1440,1000 --force-device-scale-factor=2 --virtual-time-budget=8000 \
    --blink-settings=preferredColorScheme="${theme#*:}" --screenshot="$tmp/raw.png" \
    http://127.0.0.1:8766/design/app-store-screenshot.html 2>/dev/null
  # A taller window than needed (headless takes the height of its hidden toolbar), cropped from the
  # top: an offset of 1, as sips takes 0 0 to mean centered. Through BMP to drop the alpha channel,
  # which App Store Connect refuses.
  sips --cropToHeightWidth 1800 2880 --cropOffset 1 0 "$tmp/raw.png" --out "$tmp/crop.png" >/dev/null
  sips -s format bmp "$tmp/crop.png" --out "$tmp/flat.bmp" >/dev/null
  sips -s format png "$tmp/flat.bmp" --out "$out/Mac-${theme%:*}.png" >/dev/null
  echo "$out/Mac-${theme%:*}.png"
done
