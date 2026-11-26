#!/bin/zsh
# Runs the in-app self-test against a fresh store in the sandbox container's tmp folder.
# Exit code 0 when every check passed.
set -u
box=~/Library/Containers/com.anton.barlist/Data/tmp
store=$box/Barlist-self.store
rm -f $store $store-shm $store-wal
APP_STORE=$store ~/Applications/Barlist.app/Contents/MacOS/Barlist --selftest
