#!/bin/bash
# Asks the running Tuck to write its current state to a file, without restarting it.
# Usage: Scripts/dump-live.sh <output file>
set -euo pipefail
OUT="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
TMP="$(getconf DARWIN_USER_TEMP_DIR)"
rm -f "$OUT"
echo "$OUT" > "$TMP/tuck-dump-request"
swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(.init("io.bagels.tuck.dump"), object: nil, userInfo: nil, deliverImmediately: true)'
for _ in $(seq 1 20); do [ -s "$OUT" ] && exit 0; sleep 0.25; done
echo "Tuck didn't answer (is it running?)" >&2; exit 1
