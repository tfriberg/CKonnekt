#!/bin/zsh
# Snapshots of the seasonal themes: each theme in light and dark, plus a
# Reduce Motion capture of Christmas. Uses APP_SEASON, the same override as
# APP_ACCENT. The sets go under /tmp/CKonnekt-seasonal by default.
#   APP_SNAPSHOT_PAGES=dashboard,settings tools/snap-seasons.sh   only those pages
set -euo pipefail
here=${0:A:h}
out=${APP_SEASON_SNAPSHOT_ROOT:-/tmp/CKonnekt-seasonal}
rm -rf "$out"
for season in christmas newyear easter midsummer; do
  APP_SNAPSHOT_DIR="$out/$season" APP_SEASON="$season" "$here/snap.sh"
done
APP_SNAPSHOT_DIR="$out/reduced-motion" APP_SEASON=christmas APP_REDUCE_MOTION=1 "$here/snap.sh"
