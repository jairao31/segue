#!/bin/zsh
# Runs the in-app self-test against a fresh store in /tmp, with fake tools that never touch the network.
# Exit code 0 when every check passed.
set -u
rm -rf ~/Library/Saved\ Application\ State/com.jaiganeshrao.grab.savedState
store=/tmp/Grab-self.store
rm -f $store $store-shm $store-wal
rm -rf /tmp/Grab-stub-tools /tmp/Grab-selftest-save
GRAB_STUB_TOOLS=1 GRAB_TOOLS_DIR=/tmp/Grab-stub-tools GRAB_SAVE_DIR=/tmp/Grab-selftest-save \
  APP_STORE=$store ~/Applications/Grab.app/Contents/MacOS/Grab --selftest
