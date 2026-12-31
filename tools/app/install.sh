#!/bin/sh
# install.sh <program>: installs nacoo on Linux for the user who runs it; without a program it takes it away again. What nacoo keeps stays.
set -e
at=$(cd "$(dirname "$0")" && pwd)
share=${XDG_DATA_HOME:-$HOME/.local/share}
bin=$HOME/.local/bin/nacoo
entry=$share/applications/com.nacoo.app.desktop
icon=$share/icons/hicolor/scalable/apps/com.nacoo.app.svg
if [ -n "$1" ]; then
    # A copy that runs keeps its file.
    rm -f "$bin"
    mkdir -p "$(dirname "$bin")" "$(dirname "$entry")" "$(dirname "$icon")"
    cp "$1" "$bin"
    cp "$at/../../data/pictures/nacoo.svg" "$icon"
    sed "s|PROGRAM|$bin|" "$at/com.nacoo.app.desktop" >"$entry"
    echo "$bin"
else
    rm -f "$bin" "$entry" "$icon" "${XDG_CONFIG_HOME:-$HOME/.config}/autostart/com.nacoo.app.desktop"
fi
# So that nacoo:// links find it.
if command -v update-desktop-database >/dev/null; then update-desktop-database -q "$share/applications"; fi
