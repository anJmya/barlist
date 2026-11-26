#!/bin/zsh
# Snapshots of the panel and the status item in light and dark, with seed data, on a fresh test store.
# Usage: tools/snap.sh                        all pages
#        APP_SNAPSHOT_PAGES=panel-tasks tools/snap.sh
# Barlist is sandboxed, so the store and shots live in its container's tmp
# folder; the PNGs are copied to /tmp/Barlist-shots afterwards. The sandbox
# cannot capture the menu bar, so this script does: status-item-menubar.png.
set -u
app=~/Applications/Barlist.app/Contents/MacOS/Barlist
box=~/Library/Containers/com.anton.barlist/Data/tmp
store=$box/Barlist-test.store
inbox=$box/Barlist-shots
shots=/tmp/Barlist-shots
rm -f $store $store-shm $store-wal
rm -rf $inbox $shots
mkdir -p $shots
APP_STORE=$store APP_SEED=1 APP_SNAPSHOT=$inbox $app &
pid=$!
for _ in {1..100}; do
  if [[ -f $inbox/status-item.rect ]]; then
    screencapture -x -R "$(cat $inbox/status-item.rect)" $shots/status-item-menubar.png && echo "SNAPSHOT $shots/status-item-menubar.png"
    break
  fi
  kill -0 $pid 2>/dev/null || break
  sleep 0.2
done
wait $pid
cp $inbox/*.png(N) $inbox/*.json(N) $shots/ 2>/dev/null
ls $shots/*.png
