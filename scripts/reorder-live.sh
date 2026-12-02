#!/bin/bash
# Asks the running Tuck to move one item beside another, as a drop in the
# settings window would. Usage: Scripts/reorder-live.sh <item id> <target id> <before|after>
set -euo pipefail
TMP="$(getconf DARWIN_USER_TEMP_DIR)"
echo "$1 $2 $3" > "$TMP/tuck-reorder-request"
swift -e 'import Foundation; DistributedNotificationCenter.default().postNotificationName(.init("io.bagels.tuck.reorder"), object: nil, userInfo: nil, deliverImmediately: true)'
