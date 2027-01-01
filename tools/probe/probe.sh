#!/bin/bash
# probe.sh <name> start <program> [args]   starts a program with the probe in it
# probe.sh <name> do <<< "commands"        runs commands and prints the answers
# probe.sh <name> settings <<< "commands"  the same in the settings, which are a program of their own
# probe.sh <name> guide <<< "commands"     the same in the guide that nacoo starts when its data has no file "onboarded"
# The probe's pipe and log are in /tmp/probe_<name>.
s=; [ "$2" = settings ] && s=.s; [ "$2" = guide ] && s=.w
here=$(cd "$(dirname "$0")" && pwd); d=/tmp/probe_$1; mkdir -p "$d"
case $2 in
start) shift 2; rm -f "$d"/in* "$d"/out*; [ "$here/probe.dylib" -nt "$here/probe.m" ] || { clang -dynamiclib -fobjc-arc -w -framework AppKit -framework QuartzCore -o "$here/probe.dylib.$$" "$here/probe.m" && mv "$here/probe.dylib.$$" "$here/probe.dylib"; } || exit 1
  PROBE_IN=$d/in PROBE_OUT=$d/out DYLD_INSERT_LIBRARIES=$here/probe.dylib "$@" </dev/null >"$d/log" 2>&1 & echo $! >"$d/pid"; disown; for i in $(seq 50); do [ -p "$d/in" ] && break; sleep 0.1; done; echo "pid $(cat "$d/pid")";;
do|settings|guide) p=$(cat "$d/pid"); [ -n "$s" ] && p=$(pgrep -P "$p" -f -- "--settings|--welcome" | head -1); p=${p:-0}
  [ -p "$d/in$s" ] || { echo "no probe in $1"; exit 1; }; n=$(wc -l <"$d/out$s"); before=$(grep -c '^done$' "$d/out$s"); [ "$p" != 0 ] && kill -0 "$p" 2>/dev/null || { echo "ended"; exit 1; }; exec 3<&0; cat <&3 >"$d/in$s" & w=$!; ( while kill -0 $w 2>/dev/null; do kill -0 "$p" 2>/dev/null || kill $w 2>/dev/null; sleep 0.2; done ) & wait $w 2>/dev/null; for i in $(seq 300); do [ "$(grep -c '^done$' "$d/out$s")" -gt "$before" ] && break; case "$(ps -o stat= -p "$p")" in ""|Z*) echo "ended"; break;; esac; sleep 0.1; done; tail -n +$((n + 1)) "$d/out$s" | grep -v '^done$';;
stop) kill "$(cat "$d/pid")" 2>/dev/null; rm -f "$d/in";;
esac
