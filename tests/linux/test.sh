#!/usr/bin/env bash
# Tests nacoo's layer for Linux with a made-up home folder and a desktop of stand-ins: nothing of the user's is read or asked. Run in
# the project's folder; needs nax, dbus, Python's dbus and gi, unshare with namespaces for users, and cpui-x beside it with
# what its scripts/test-wayland.sh needs.
set -euo pipefail
cd "$(dirname "$0")/../.."
NAX="${NAX_BIN:-nax}"
T="$(mktemp -d)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p build "$T/bin" "$T/run" "$T/home/sub"
"$NAX" build -o build/data tools/data.x
build/data >src/mac/linux_data.x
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
Space F1 A .
not bound Taken by another program"
same "what the portal is asked" "$(cat "$T/said")" "Register com.nacoo.app
CreateSession
bound launcher LOGO+space Show Launcher
bound command:search-emoji CTRL+SHIFT+period Search Emoji
Close
CreateSession
bound launcher ALT+F1 Show Launcher
Close
CreateSession"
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
"$NAX" build -o build/calculator tests/linux/calculator.x
same "what the calculator asks" "$("${own[@]}" build/calculator)" "region 7 . 3 1 4
ahead -18000 -14400 19800 0
by hours 19800 -18000
no zone true true
Wednesday, 1 July, 2026
星期三, 1 七月
2025-12-31T04:00:00-05:00
04:00 04:00:07
3 days ago yesterday tomorrow in 12 days
前天 今天 后天 12天后"
python3 tests/calculator/simd.py "$(uname -m | sed 's/x86_64/amd64/; s/aarch64/arm64/')" >build/simd.x
"$NAX" build -o build/simd build/simd.x
"$NAX" build -o build/scan tests/calculator/scan.x
same "the calculator's asm" "$(build/simd | sed 's/[0-9]* cases/all/' && build/scan && echo scan)" "simd: all
scan"
# Files that are damaged or mean harm: nothing ends or waits for ever.
"$NAX" build -o build/damaged tests/linux/damaged.x
python3 tests/linux/damaged.py "$T/bad"
damaged() { local data="$1"; shift; "${own[@]}" XDG_DATA_HOME="$T/none" XDG_DATA_DIRS="$data" timeout 40 build/damaged "$@" || echo "ended with $?"; }
same "drawings beyond the limits have no picture" "$(damaged "$T/none" pictures "$T"/bad/pictures/*)" "a_good.svg 1
b_exponent.svg 1
c_paints.svg 1
d_itself.svg 1
e_tiny.svg 1
f_ends.svg 1
g_groups.svg 0
h_layers.svg 0
i_uses.svg 0
j_dashes.svg 0
k_zigzag.svg 0
l_attributes.svg 0
m_selectors.svg 0
n_pipe.png 0"
same "damaged caches of a theme" "$(for one in sound ring no-lists no-folders no-pictures; do echo "$one $(damaged "$T/bad/$one" icons fine)"; done)" "sound fine true
ring fine false
no-lists fine false
no-folders fine false
no-pictures fine false"
same "apps in folders that lead to each other" "$(damaged "$T/bad/links" apps)" "one
more-two"
# On a volume of its own, in a namespace where that needs no rights: a trash that is a link is another's.
mkdir "$T/volume" "$T/elsewhere"
same "a trash that is a link" "$("${own[@]}" unshare -rm sh -c 'mount -t tmpfs none "$1" && cd "$1" && echo a >a && echo b >b && ln -s "$2" .Trash-0 && ln -s "$2" .Trash && build="$3" && "$build" trash "$1/a"; rm .Trash-0; "$build" trash "$1/b"; ls -A . .Trash-0/files "$2"' sh "$T/volume" "$T/elsewhere" "$PWD/build/damaged" 2>&1 | sed "s|$T||")" "false Operation not permitted
true 
.:
.Trash
.Trash-0
a

.Trash-0/files:
b

/elsewhere:"
# The program in cpui-x's stand-in for a compositor: it finds an app and a file, opens them, and keeps what another program copies but not
# what a password manager does.
"$NAX" build -o build/nacoo src/main.x
mkdir -p "$T/home/.local/share/applications" "$T/home/.config" "$T/home/Documents" "$T/nacoo"
printf '[Desktop Entry]\nType=Application\nName=Zebra Crossing\nExec="%s/bin/opens" "a b" %%F\n' "$T" >"$T/home/.local/share/applications/zebra.desktop"
printf '[Desktop Entry]\nType=Application\nName=Reader\nExec=%s/bin/opens %%f\nMimeType=text/plain;\n' "$T" >"$T/home/.local/share/applications/reader.desktop"
printf '#!/bin/sh\nprintf "%%s|" "$@" >>"%s/opened"\n' "$T" >"$T/bin/opens"
printf '[Default Applications]\ntext/plain=reader.desktop\n' >"$T/home/.config/mimeapps.list"
echo words >"$T/home/Documents/year report.txt"
printf 'files=1\nfiles.launcher=1\n' >"$T/nacoo/settings"
printf '#!/bin/sh\nexec env -i PATH="%s" HOME="%s" NACOO_HOME="%s" XDG_CURRENT_DESKTOP=test XDG_DATA_DIRS="%s" LANG=C.UTF-8 XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" WAYLAND_DISPLAY="$WAYLAND_DISPLAY" DBUS_SESSION_BUS_ADDRESS="unix:path=%s" build/nacoo "$@"\n' "$T/bin:/usr/bin:/bin" "$T/home" "$T/nacoo" "$T/none" "$T/bus" >"$T/nacoo.sh"
printf '#!/bin/sh\nexec "%s" --show\n' "$T/nacoo.sh" >"$T/start"
chmod +x "$T/nacoo.sh" "$T/start" "$T/bin/opens"
in_compositor() { bash ../cpui-x/scripts/test-wayland.sh "$T/start" "$@" >"$T/log" 2>&1 || true; }
# z, e, b and Return; r, e, p, o and Return.
in_compositor wait,600 focus key,44 key,18 key,48 wait,200 key,28 wait,300
same "an app that is found and opened" "$(cat "$T/opened")" "a b|"
rm "$T/opened"
in_compositor wait,900 focus key,19 key,18 key,25 key,24 wait,300 key,28 wait,300
same "a file that is found and opened" "$(cat "$T/opened")" "$T/home/Documents/year report.txt|"
in_compositor wait,600 offer,text/plain\;charset=utf-8,seen wait,300 offer,text/plain\;charset=utf-8,hidden,x-kde-passwordManagerHint,secret wait,300
same "what is copied elsewhere" "$(cat "$T/nacoo/"*clip* 2>/dev/null | grep -ao 'seen\|hidden')" "seen"
# One beyond the limit is not kept.
truncate -s 150M "$T/large"
in_compositor wait,600 offer,image/png,@"$T/large" wait,1500 offer,text/plain\;charset=utf-8,later wait,300
same "a copied picture that is too large" "$(cat "$T/nacoo/"*clip* 2>/dev/null | grep -ao 'seen\|later'; ls "$T/nacoo/pictures")" "seen
later"
# What another start of it asks for. A link is one thing, whatever is in it; what `--toggle` names is an app, an action or a command.
asks() {
    printf '#!/bin/sh\n(sleep 0.6; "%s" "$ASK" "$FOR") &\nexec "%s" --show\n' "$T/nacoo.sh" "$T/nacoo.sh" >"$T/start"
    ASK="$1" FOR="$2" in_compositor wait,1500
}
echo "0.50 0" >"$T/home/sink"
asks --show 'nacoo:x
Ttoggle:system-action:toggle-mute
Gsystem-action:toggle-mute'
same "a link with a line break" "$(cat "$T/home/sink")" "0.50 0"
asks --toggle system-action:toggle-mute
same "an action that is toggled" "$(cat "$T/home/sink")" "0.50 1"
rm "$T/opened"
asks --toggle zebra
same "an app that is toggled" "$(cat "$T/opened")" "a b|"
: >"$T/program"
same "what is installed" "$("${own[@]}" sh tools/app/install.sh "$T/program"; desktop-file-validate "$T/home/.local/share/applications/com.nacoo.app.desktop"; grep Exec "$T/home/.local/share/applications/com.nacoo.app.desktop"; cd "$T/home/.local"; find bin share -name '*nacoo*' | sort)" "$T/home/.local/bin/nacoo
Exec=\"$T/home/.local/bin/nacoo\" --show %u
bin/nacoo
share/applications/com.nacoo.app.desktop
share/icons/hicolor/scalable/apps/com.nacoo.app.svg"
same "what is taken away again" "$("${own[@]}" sh tools/app/install.sh; cd "$T/home/.local"; find bin share -name '*nacoo*')" ""
exit $failed
