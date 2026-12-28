#!/bin/bash
# run.sh build|gui <command>: syncs, then runs the command in the repository on the Mac that builds and tests, one at a time.
# NACOO_MAC is its name for ssh, NACOO_NAX the folder of nax there. Compilers share one lock; programs with windows share the other, because they take the keyboard from each other.
: "${NACOO_MAC:?the name ssh has for the Mac that builds}"
case $1 in build) lock=res/mm.lock;; gui) lock=res/gui.lock;; *) sed -n 2,3p "$0"; exit 2;; esac
"$(dirname "$0")/sync.sh" || exit 1
ssh "$NACOO_MAC" "bash -s" <<E
l=\$HOME/Code/agents/$lock; while ! mkdir \$l 2>/dev/null; do sleep 0.5; done; echo "\$\$ nacoo \$(date +%T)" > \$l.who
trap '[ "\$(cut -d" " -f1 '\$l'.who)" = \$\$ ] && rmdir '\$l EXIT; trap 'exit 1' HUP INT TERM
export PATH=/opt/homebrew/bin:\$HOME/.cargo/bin:\$PATH NAX_ROOT=${NACOO_NAX:-\$HOME/nax}; cd ~/Code/agents/${NACOO_REMOTE:-nacoo}
$2
E
