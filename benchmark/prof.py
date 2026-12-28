#!/usr/bin/env python3
"""prof.py <start|idle|both> <name>=<program> [...]

Samples a program in a scene of bench.py: from its start until it rests, or 6 s with the launcher open. The call trees go to
/tmp/nacoo_prof_<name>_<scene>.txt. Run it under the gui lock; a program built without -s has the names of its functions."""
import os, subprocess, sys, time

src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "bench.py")).read()
exec(src[:src.index("rounds, apps, only, raw =")].replace("os.path.abspath(__file__)", repr(os.path.join(os.path.dirname(os.path.abspath(__file__)), "bench.py"))))
for a in sys.argv[2:]:
    k, v = a.split("=", 1)
    app = App(k, os.path.abspath(v))
    app.window = 0
    first = subprocess.Popen(["sample", os.path.basename(app.program), "4", "1", "-wait", "-mayDie", "-file", f"/tmp/nacoo_prof_{k}_start.txt"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) if sys.argv[1] != "idle" else None
    if first:
        time.sleep(1)
    app.start()
    try:
        app.probe("wait 1200")
        app.rest()
        print(k, "start CPU", round(app.cpu(), 1), "memory", [round(x, 1) for x in app.memory()])
        if first:
            first.wait()
        if sys.argv[1] != "start":
            c = app.cpu()
            subprocess.run(["sample", str(app.pid), "6", "1", "-file", f"/tmp/nacoo_prof_{k}_idle.txt"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            print(k, "idle, sampled: CPU", round(app.cpu() - c, 1))
    finally:
        app.stop()
