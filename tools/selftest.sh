#!/bin/zsh
# Runs the in-app self-test against a fresh store in /tmp, with fake tools that never touch the network.
# Exit code 0 when every check passed.
set -u
rm -rf ~/Library/Saved\ Application\ State/com.jaiganeshrao.segue.savedState
store=/tmp/Segue-self.store
rm -f $store $store-shm $store-wal $store.practice.json
rm -rf /tmp/Segue-self-tools /tmp/Segue-selftest-save
SEGUE_STUB_TOOLS=1 SEGUE_TOOLS_DIR=/tmp/Segue-self-tools SEGUE_SAVE_DIR=/tmp/Segue-selftest-save \
  APP_STORE=$store ~/Applications/Segue.app/Contents/MacOS/Segue --selftest
