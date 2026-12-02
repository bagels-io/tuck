#!/bin/bash
# Builds Tuck, installs it to /Applications and (re)launches it.
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build-app.sh

osascript -e 'tell application id "io.bagels.tuck" to quit' >/dev/null 2>&1 || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  pgrep -x Tuck >/dev/null || break
  sleep 0.3
done
pkill -x Tuck 2>/dev/null || true

rm -rf /Applications/Tuck.app
cp -R dist/Tuck.app /Applications/Tuck.app
# Launch through Launch Services, not the binary, so Tuck's own
# Accessibility grant applies (not the terminal's).
open /Applications/Tuck.app
echo "Installed /Applications/Tuck.app"
