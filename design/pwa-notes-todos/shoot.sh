#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p previews

shoot() {
  npx playwright screenshot --viewport-size="$2,$3" --wait-for-timeout=300 \
    "file://$PWD/app.html?$4" "previews/$1.png" >/dev/null
}

for S in A B; do
  shoot "$S-iphone-notes" 393 852 "style=$S&view=notes&os=ios"
  shoot "$S-iphone-note" 393 852 "style=$S&view=notes&detail=1&os=ios"
  shoot "$S-iphone-todos" 393 852 "style=$S&view=todos&os=ios"
  shoot "$S-iphone-task" 393 852 "style=$S&view=todos&detail=1&task=2&os=ios"
  shoot "$S-android-notes" 412 915 "style=$S&view=notes&os=android&sync=offline"
  shoot "$S-android-todos" 412 915 "style=$S&view=todos&os=android&sync=offline"
  shoot "$S-ipad-portrait-notes" 834 1194 "style=$S&view=notes&os=ipados"
  shoot "$S-ipad-portrait-todos" 834 1194 "style=$S&view=todos&os=ipados"
  shoot "$S-ipad-landscape-notes" 1194 834 "style=$S&view=notes&os=ipados"
  shoot "$S-ipad-landscape-todos" 1194 834 "style=$S&view=todos&os=ipados"
  shoot "$S-sync" 393 852 "style=$S&view=notes&os=ios&sync=offline&sheet=sync"
  shoot "$S-conflict" 393 852 "style=$S&view=notes&os=ios&sync=conflict&sheet=conflict"
  shoot "$S-install" 393 852 "style=$S&view=notes&os=ios&sheet=install"
done

npx playwright screenshot --viewport-size=1280,860 --wait-for-timeout=800 --full-page \
  "file://$PWD/compare.html" comparison.png >/dev/null

echo "Wrote 26 previews and comparison.png"
