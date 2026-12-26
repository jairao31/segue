#!/bin/zsh
# Snapshots of every page in light and dark, with seed data, on a fresh test store.
# Usage: tools/snap.sh            all pages
#        APP_SNAPSHOT_PAGES=all,settings tools/snap.sh
#        tools/snap.sh -AppleShowScrollBars Always     see the scroll bars as people with a mouse see them
set -u
app=~/Applications/Segue.app/Contents/MacOS/Segue
store=/tmp/Segue-test.store
shots=/tmp/Segue-shots
# A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert.
rm -rf ~/Library/Saved\ Application\ State/com.jaiganeshrao.segue.savedState
# Seed data only fills an empty store, so start from nothing.
rm -f $store $store-shm $store-wal $store.practice.json
rm -rf $shots
rm -rf /tmp/Segue-stub-tools
# The real app opens at the saved window size. Put it back, also when a run crashes.
frame=$(defaults read com.jaiganeshrao.segue "NSWindow Frame main" 2>/dev/null)
trap '[ -n "$frame" ] && defaults write com.jaiganeshrao.segue "NSWindow Frame main" "$frame"' EXIT
SEGUE_STUB_TOOLS=1 SEGUE_TOOLS_DIR=/tmp/Segue-stub-tools SEGUE_SAVE_DIR=/tmp/Segue-seed-files \
  APP_STORE=$store APP_SEED=${APP_SEED:-1} APP_SNAPSHOT=$shots $app "$@"
