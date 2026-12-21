#!/bin/bash
# Run by the "Install" scheme: puts the built app in Applications and opens it.
set -euo pipefail
APP="$BUILT_PRODUCTS_DIR/VOComeAgain.app"
codesign --verify --deep --strict "$APP"
pkill -x "VOComeAgain" 2>/dev/null || true
sleep 1
rm -rf "/Applications/VOComeAgain.app"
ditto "$APP" "/Applications/VOComeAgain.app"
open "/Applications/VOComeAgain.app"
