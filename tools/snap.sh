#!/bin/zsh
# Snapshots of every page in light and dark, with seed data, on a fresh test store.
# Usage: tools/snap.sh            all pages
#        APP_SNAPSHOT_PAGES=all,settings tools/snap.sh
#        tools/snap.sh -AppleShowScrollBars Always     see the scroll bars as people with a mouse see them
set -u
app=~/Applications/Grab.app/Contents/MacOS/Grab
store=/tmp/Grab-test.store
shots=/tmp/Grab-shots
# A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert.
rm -rf ~/Library/Saved\ Application\ State/com.jaiganeshrao.grab.savedState
# Seed data only fills an empty store, so start from nothing.
rm -f $store $store-shm $store-wal
rm -rf $shots
rm -rf /tmp/Grab-stub-tools
GRAB_STUB_TOOLS=1 GRAB_TOOLS_DIR=/tmp/Grab-stub-tools GRAB_SAVE_DIR=/tmp/Grab-seed-files \
  APP_STORE=$store APP_SEED=1 APP_SNAPSHOT=$shots $app "$@"
