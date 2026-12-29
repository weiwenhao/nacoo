#!/usr/bin/env bash
# Tests nacoo's layer for Linux with a made-up home folder and a desktop of stand-ins: nothing of the user's is read or asked. Run in
# the project's folder; needs nax, dbus, Python's dbus and gi, and cpui-x beside it with what
# its scripts/test-wayland.sh needs.
set -euo pipefail
cd "$(dirname "$0")/../.."
NAX="${NAX_BIN:-nax}"
T="$(mktemp -d)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p build "$T/bin" "$T/run" "$T/home/sub"
"$NAX" build -o build/linux_actions tests/linux/actions.x
# A bus that starts no program of the system.
cat >"$T/bus.conf" <<END
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:path=$T/bus</listen><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
END
dbus-daemon --config-file="$T/bus.conf" --nofork --nopidfile &
for _ in $(seq 100); do [ -S "$T/bus" ] && break; sleep 0.02; done
# wpctl keeps two devices in files; the others write down what they are told.
cat >"$T/bin/wpctl" <<'END'
#!/usr/bin/env python3
import os, sys
a = sys.argv[1:]
at = os.environ['HOME'] + '/' + ('sink' if '@DEFAULT_AUDIO_SINK@' in a else 'source')
level, muted = open(at).read().split() if os.path.exists(at) else ('0.98', '0')
if a[0] == 'get-volume': print('Volume:', level + (' [MUTED]' if muted == '1' else '')); sys.exit()
if a[0] == 'set-mute': muted = {'toggle': '10'[int(muted)]}.get(a[2], a[2])
if a[0] == 'set-volume':
    v = a[-1]
    level = float(level) + float(v[:-2]) / 100 if v[-1] == '+' else float(level) - float(v[:-2]) / 100 if v[-1] == '-' else float(v[:-1]) / 100
    level = '%.2f' % max(0, min(level, float(a[2]) if a[1] == '-l' else 1.5))
open(at, 'w').write(level + ' ' + muted)
END
printf '#!/bin/sh\necho "gsettings $*" >>"%s/said"\n' "$T" >"$T/bin/gsettings"
chmod +x "$T"/bin/*
echo first >"$T/home/a b.txt"
echo second >"$T/home/sub/a b.txt"
own=(env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T/home" XDG_RUNTIME_DIR="$T/run" XDG_CURRENT_DESKTOP=test DBUS_SESSION_BUS_ADDRESS="unix:path=$T/bus" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$T/bus")
touch "$T/said"
"${own[@]}" python3 tests/linux/desktop.py "$T/said" >"$T/ready" &
for _ in $(seq 100); do grep -q ready "$T/ready" 2>/dev/null && break; sleep 0.05; done
grep -q ready "$T/ready"
failed=0
# same <what> <lines there are> <lines that should be>
same() { if diff <(echo "$3") <(echo "$2"); then echo "passed: $1"; else echo "FAILED: $1"; failed=1; fi; }
got="$("${own[@]}" build/linux_actions)"
same "what is told after an action" "$got" "restart 2 restart	Somebody is at work
toggle-mute 3 98	1
volume-up 3 100	0
volume-0 3 0	0
set-volume 3 35	0
toggle-microphone-mute 4 1
toggle-system-appearance 0 Dark Appearance
toggle-bluetooth 0 Bluetooth On
toggle-bluetooth 0 Bluetooth Off
trash true true true
trash of what is not there false No such file or directory"
same "what the system is asked" "$(cat "$T/said")" "Lock
Suspend True
PowerOff True
Terminate
loud PlayPause
loud Next
loud Previous
gsettings set org.gnome.desktop.interface color-scheme prefer-dark
Set org.bluez.Adapter1 Powered True
Set org.bluez.Adapter1 Powered False
ShowFolders trash:///
ShowItems file://$T/home/a%20b.txt"
: >"$T/said"
same "shortcuts that the desktop binds" "$("${own[@]}" XDG_CURRENT_DESKTOP=GNOME build/linux_actions hotkeys)" "pressed 1
pressed -1
pressed 0
Space F1 A ."
same "what the portal is asked" "$(cat "$T/said")" "Register dev.nacoo
CreateSession
bound launcher LOGO+space Show Launcher
bound command:search-emoji CTRL+SHIFT+period Search Emoji
Close
CreateSession
bound launcher ALT+F1 Show Launcher"
names="$(cat src/*.x | python3 -c "
import re, sys
calls = r\"act\('[^']*', '[^']*', |command\('[^']*', '[^']*', |menu\.add\([^\n]*?, |paste_symbol\(|empty\(ui, |(?:symbol|mini)\w*\([^\n']*\"
print(*sorted(set(re.findall(r\"\b(?:\" + calls + r\")'([a-z0-9]+(?:\.[a-z0-9]+)*)'(?=[,)])\", sys.stdin.read()))))")"
[ "$(wc -w <<<"$names")" -gt 60 ]
same "symbols that have no picture" "$("${own[@]}" build/linux_actions symbols $names)" ""
bin="$T/home/.local/share/Trash"
same "the files in the trash" "$(cd "$bin/files" && find . -type f -o -type d | sort; cat "$bin/files/a b.txt" "$bin/files/a b.2.txt")" ".
./a b.2.txt
./a b.txt
./sub
first
second"
same "where they were" "$(cat "$bin/info/"*.trashinfo | sed 's/[0-9]\{4\}-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/then/')" "[Trash Info]
Path=$T/home/sub/a%20b.txt
DeletionDate=then
[Trash Info]
Path=$T/home/a%20b.txt
DeletionDate=then
[Trash Info]
Path=$T/home/sub
DeletionDate=then"
# The program in cpui-x's stand-in for a compositor: it finds an app and a file, opens them, and keeps what another program copies but not
# what a password manager does.
"$NAX" build -o build/data tools/data.x
build/data >src/mac/linux_data.x
"$NAX" build -o build/nacoo src/main.x
mkdir -p "$T/home/.local/share/applications" "$T/home/.config" "$T/home/Documents" "$T/nacoo"
printf '[Desktop Entry]\nType=Application\nName=Zebra Crossing\nExec="%s/bin/opens" "a b" %%F\n' "$T" >"$T/home/.local/share/applications/zebra.desktop"
printf '[Desktop Entry]\nType=Application\nName=Reader\nExec=%s/bin/opens %%f\nMimeType=text/plain;\n' "$T" >"$T/home/.local/share/applications/reader.desktop"
printf '#!/bin/sh\nprintf "%%s|" "$@" >>"%s/opened"\n' "$T" >"$T/bin/opens"
printf '[Default Applications]\ntext/plain=reader.desktop\n' >"$T/home/.config/mimeapps.list"
echo words >"$T/home/Documents/year report.txt"
printf 'files=1\nfiles.launcher=1\n' >"$T/nacoo/settings"
printf '#!/bin/sh\nexec env -i PATH="%s" HOME="%s" NACOO_HOME="%s" XDG_CURRENT_DESKTOP=test XDG_DATA_DIRS="%s" LANG=C.UTF-8 XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" WAYLAND_DISPLAY="$WAYLAND_DISPLAY" DBUS_SESSION_BUS_ADDRESS="unix:path=%s" build/nacoo --show\n' "$T/bin:/usr/bin:/bin" "$T/home" "$T/nacoo" "$T/none" "$T/bus" >"$T/start"
chmod +x "$T/start" "$T/bin/opens"
in_compositor() { bash ../cpui-x/scripts/test-wayland.sh "$T/start" "$@" >"$T/log" 2>&1 || true; }
# z, e, b and Return; r, e, p, o and Return.
in_compositor wait,600 focus key,44 key,18 key,48 wait,200 key,28 wait,300
same "an app that is found and opened" "$(cat "$T/opened")" "a b|"
rm "$T/opened"
in_compositor wait,900 focus key,19 key,18 key,25 key,24 wait,300 key,28 wait,300
same "a file that is found and opened" "$(cat "$T/opened")" "$T/home/Documents/year report.txt|"
in_compositor wait,600 offer,text/plain\;charset=utf-8,seen wait,300 offer,text/plain\;charset=utf-8,hidden,x-kde-passwordManagerHint,secret wait,300
same "what is copied elsewhere" "$(cat "$T/nacoo/"*clip* 2>/dev/null | grep -ao 'seen\|hidden')" "seen"
: >"$T/program"
same "what is installed" "$("${own[@]}" sh tools/app/install.sh "$T/program"; desktop-file-validate "$T/home/.local/share/applications/dev.nacoo.desktop"; grep Exec "$T/home/.local/share/applications/dev.nacoo.desktop"; cd "$T/home/.local"; find bin share -name '*nacoo*' | sort)" "$T/home/.local/bin/nacoo
Exec=\"$T/home/.local/bin/nacoo\" --show %u
bin/nacoo
share/applications/dev.nacoo.desktop
share/icons/hicolor/scalable/apps/dev.nacoo.svg"
same "what is taken away again" "$("${own[@]}" sh tools/app/install.sh; cd "$T/home/.local"; find bin share -name '*nacoo*')" ""
exit $failed
