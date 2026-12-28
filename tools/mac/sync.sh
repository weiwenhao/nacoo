#!/bin/sh
# sync.sh: this repository to the Mac that builds and runs it, there into ~/Code/agents/$NACOO_REMOTE
cd "$(dirname "$0")/../.."
rsync -a --delete --exclude .git --exclude ref --exclude build --exclude 'build_*' --exclude nax/lib --exclude target --exclude probe.dylib ./ "${NACOO_MAC:?the name ssh has for the Mac that builds}":Code/agents/${NACOO_REMOTE:-nacoo}/
