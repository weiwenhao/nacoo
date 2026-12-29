#!/usr/bin/env bash
# Tests nacoo's layer for Linux with a made-up home folder and a desktop of stand-ins: nothing of the user's is read or asked. Run in
# the project's folder; needs nax, dbus and Python's dbus and gi.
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
: >"$T/nacoo"
same "what is installed" "$("${own[@]}" sh tools/app/install.sh "$T/nacoo"; desktop-file-validate "$T/home/.local/share/applications/dev.nacoo.desktop"; grep Exec "$T/home/.local/share/applications/dev.nacoo.desktop"; cd "$T/home/.local"; find . -name '*nacoo*' | sort)" "$T/home/.local/bin/nacoo
Exec=\"$T/home/.local/bin/nacoo\" --show %u
./bin/nacoo
./share/applications/dev.nacoo.desktop
./share/icons/hicolor/scalable/apps/dev.nacoo.svg"
same "what is taken away again" "$("${own[@]}" sh tools/app/install.sh; cd "$T/home/.local"; find . -name '*nacoo*')" ""
exit $failed
