#!/usr/bin/env python3
"""bench.py <rounds> <name>=<program> [...] [only=scene,scene] [json=file]

Runs the programs in turn through the same input, on the same data, and says what each scene cost: nacoo in Rust, nacoo in nax,
and the Tinycast it is made after (a program called Tinycast gets its own flags, links and data files). Run it under the gui lock
on the Mac for tests. Medians of the rounds are shown, those that json=file has from runs before included, so that a round can be
run at a time. A round takes about four minutes a program; long use, in the first round only, two and a half more.

CPU is that of the program with every process it started; that of the system's window server is a row of its own. Times on the
screen are from the input to the first changed pixel, taken from pictures of the screen, so a step of the display (16.7 ms) is in them."""
import ctypes, json, os, plistlib, random, re, shutil, sqlite3, statistics, struct, subprocess, sys, time, zlib

here = os.path.dirname(os.path.abspath(__file__))
PROBE = os.path.join(here, "../tools/probe/probe.sh")
WORK = "/private/tmp/nacoo_bench"
CLIPS, FILES, TIMES, SHOTS = 1000, 20000, 20, 20
WORDS = "report invoice draft holiday budget meeting photo summary design letter recipe backup".split()
PAGES = "clipboard file-search emoji applications system-settings system-actions commands fallbacks permissions about general".split()
LIST, HEAD, ALL = "0,46,750,377", "0,0,750,46", "-"
# What Tinycast has and nacoo has not is switched off, so that it is measured doing the same.
OFF = """clipboardTextSearchEnabled notesEnabled customCommandsEnabled snippetsEnabled navigationEnabled windowManagementEnabled
quicklinksEnabled appleShortcutsEnabled calendarEnabled aiEnabled mcpEnabled quickActionsEnabled extensionsEnabled dictationEnabled
settingsFileEnabled iCloudSyncEnabled automaticallyCheckForUpdates supportReminders fileSearchShowInLauncher""".split()

libc = ctypes.CDLL("/usr/lib/libSystem.dylib")


def usage(pid):
    """CPU in ms, of itself and of the children it has waited for, and the memory in MB now and at most."""
    b = (ctypes.c_uint64 * 64)()
    if libc.proc_pid_rusage(pid, 4, ctypes.byref(b)):
        return 0, 0, 0
    return sum(b[i] for i in (2, 3, 12, 13)) * 125 / 3 / 1e6, b[9] / 1048576, b[30] / 1048576


def tree(pid):
    kids = {}
    for line in subprocess.run(["ps", "-axo", "pid=,ppid="], capture_output=True, text=True).stdout.splitlines():
        p, of = map(int, line.split())
        kids.setdefault(of, []).append(p)
    found, i = [pid], 0
    while i < len(found):
        found += kids.get(found[i], [])
        i += 1
    return found


def server():
    line = subprocess.run("ps -o time= -p $(pgrep -x WindowServer)", shell=True, capture_output=True, text=True).stdout
    m, s = line.strip().rsplit(":", 1)
    return (sum(int(x) * 60 ** i for i, x in enumerate(reversed(m.split(":")))) * 60 + float(s)) * 1000


def files():
    """A folder with many files, the same every time; none of them has anything in it."""
    top = WORK + "/files"
    if os.path.exists(top + "/done"):
        return top
    shutil.rmtree(top, ignore_errors=True)
    n = 0
    while n < FILES:
        d = f"{top}/{WORDS[n // 50 % 12]} {n // 600}/{WORDS[n // 50 % 7]}-{n // 50}"
        os.makedirs(d)
        for i in range(50):
            open(f"{d}/{WORDS[(n * 7 + i) % 12]} {WORDS[(n + i * 5) % 11]} {n + i}.{('txt', 'md', 'pdf', 'png', 'swift')[i % 5]}", "w").close()
        n += 50
    open(top + "/done", "w").close()
    return top


def shots():
    """Pictures as large as those of a 4K screen, each another: a window's worth of lines of text on white."""
    top = WORK + "/shots"
    paths = [f"{top}/{i}.png" for i in range(SHOTS)]
    if os.path.exists(top + "/done"):
        return paths
    os.makedirs(top, exist_ok=True)

    def part(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    for path in paths:
        chance = random.Random(path)
        white, rows = b"\0" + b"\xff" * 3840 * 3, []
        while len(rows) < 2160:
            ink = [bytes([chance.choice((40, 90, 255, 255))]) * 3 * chance.randint(2, 9) for _ in range(chance.randint(60, 600))]
            line = b"\0" + b"\xff" * 360 + b"".join(ink)
            rows += [line[:len(white)].ljust(len(white), b"\xff")] * 22 + [white] * 18
        with open(path, "wb") as f:
            f.write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", 3840, 2160, 8, 2, 0, 0, 0))
                    + part(b"IDAT", zlib.compress(b"".join(rows[:2160]), 6)) + part(b"IEND", b""))
    open(top + "/done", "w").close()
    return paths


# Puts pictures on a pasteboard one after the other, as another program: what it needs for that is not the measured one's.
COPY = """ObjC.import('AppKit')
function run(a) {
    const board = $.NSPasteboard.pasteboardWithName(a[0])
    for (const path of a.slice(1)) {
        board.clearContents
        board.setDataForType($.NSData.dataWithContentsOfFile(path), 'public.png')
        delay(1)
    }
}"""


def clip(i):
    return f"{WORDS[i % 12]} {WORDS[i * 5 % 11]} number {i}, 剪贴板里的一行字"


class App:
    def __init__(self, name, program):
        self.name, self.program = name, program
        self.theirs = os.path.basename(program) == "Tinycast"
        self.scheme = "tinycast" if self.theirs else "nacoo"
        self.panel = "PalettePanel" if self.theirs else "NacooPanel"
        self.show = "reopen" if self.theirs else "open nacoo://command/launcher"

    def probe(self, commands, of="do"):
        return subprocess.run([PROBE, self.name, of], input=commands + "\n", capture_output=True, text=True, env=self.env).stdout

    def start(self):
        """With new data, as after it was installed; open() starts it again with what it has."""
        home, args = f"{WORK}/{self.name}", []
        shutil.rmtree(home, ignore_errors=True)
        # Without it both think they may not read the disk, and there is no file search.
        os.makedirs(home + "/Library/Application Support/com.apple.TCC")
        open(home + "/Library/Application Support/com.apple.TCC/TCC.db", "w").close()
        now = int(time.time())
        rows = [(i + 1, now - 80000 + i * 60, clip(i)) for i in range(CLIPS)]
        self.env = dict(os.environ, CFFIXED_USER_HOME=home, HOME=home, NACOO_HOME=home + "/data", NACOO_BOARD=f"nacoo_bench_{self.name}", PROBE_FIRST=self.show)
        # What macOS gives the app when it opens it.
        with open(os.path.join(os.path.dirname(self.program), "../Info.plist"), "rb") as f:
            self.env.update(plistlib.load(f).get("LSEnvironment", {}))
        if self.theirs:
            data = home + "/Library/Application Support/com.abueammar.tinycast"
            os.makedirs(data)
            open(data + "/onboarded", "w").close()
            db = sqlite3.connect(data + "/clipboard.sqlite3")
            db.executescript(SCHEMA)
            db.executemany("INSERT INTO items VALUES(?,'text',?,NULL,?,'com.apple.Notes',NULL)",
                           [(f"00000000-0000-4000-8000-{i:012d}", text, at) for i, at, text in rows])
            db.commit()
            db.close()
            for k in OFF:
                args += ["-" + k, "NO"]
            args += ["-fileSearchEnabled", "YES", "-fileSearchScopes", f'("{files()}")', "-compactMode", "NO", "-showInMenuBar", "NO",
                     "-appearance", "light", "-AppleLanguages", '("zh-Hans")']
        else:
            os.makedirs(home + "/data")
            with open(home + "/data/settings", "w") as f:
                f.write(f"look=1\ncompact=0\nmenubar=0\nlanguage=zh-Hans\nfiles=1\nfiles.scopes={files()}\n")
            with open(home + "/data/clips", "w") as f:
                f.writelines(f"{i}\t{at}\tT\tcom.apple.Notes\t0\t{text}\n" for i, at, text in rows)
        self.args = args
        self.open()

    def open(self):
        out = subprocess.run([PROBE, self.name, "start", self.program] + self.args, env=self.env, capture_output=True, text=True).stdout
        self.pid = int(out.split()[1])

    def stop(self):
        subprocess.run([PROBE, self.name, "stop"], env=self.env)

    def cpu(self):
        return sum(usage(p)[0] for p in tree(self.pid))

    def memory(self):
        each = [usage(p) for p in tree(self.pid)]
        return sum(m for _, m, _ in each), each[0][2]

    def rest(self, most=30):
        """Until it does nothing any more; says how much it did."""
        first = last = self.cpu()
        for _ in range(most * 2):
            time.sleep(0.5)
            now = self.cpu()
            if now - last < 3:
                break
            last = now
        return now - first

    def cost(self, commands, of="do"):
        a, w = self.cpu(), server()
        self.probe(commands + "\nwait 250", of)
        b = self.cpu()
        self.window += server() - w
        return b - a

    def timed(self, title, part, commands, again=""):
        """The middle half of the times on the screen, as a mean: the display shows a change only every 16.7 ms."""
        text = "\n".join(f"time {self.panel} {part} {c}\nwait 120" + (f"\n{again}\nwait 350" if again else "") for c in commands)
        got = sorted(float(m) for m in re.findall(r"^time ([\d.]+)", self.probe(text), re.M))
        if len(got) < len(commands) * 2 // 3:
            self.probe(f"shot {WORK}/{self.name}.png {self.panel} 40")
            sys.exit(f"{self.name}: {title}: nothing moved on the screen after {commands[0]}: {got}, see {WORK}/{self.name}.png")
        q = len(got) // 4
        return statistics.mean(got[q:len(got) - q])

    def front(self, what):
        wins = self.probe("wins")
        if not re.search(r"^\S*%s .*\{750, 475\}\} .*visible 1 key 1" % self.panel, wins, re.M):
            sys.exit(f"{self.name}: no panel for {what}\n{wins}")

    def hide(self):
        """Escape goes back a step at a time; only a window that is there gets it."""
        for _ in range(5):
            if not any(self.panel in l and "visible 1" in l for l in self.probe("wins").splitlines()):
                return
            self.probe("key 53\nwait 250")
        sys.exit(f"{self.name}: the panel does not close")

    def go(self, screen):
        self.probe(f"open {self.scheme}://command/{screen}\nwait 700")
        self.front(screen)


SCHEMA = """
CREATE TABLE items(id TEXT NOT NULL UNIQUE, kind TEXT NOT NULL, text TEXT, image_path TEXT, created_at REAL NOT NULL, source_app TEXT, pinned_at REAL);
CREATE INDEX items_created_at ON items(created_at);
CREATE INDEX items_pinned_at ON items(pinned_at) WHERE pinned_at IS NOT NULL;
CREATE VIRTUAL TABLE items_fts USING fts5(text, content='items', content_rowid='rowid', tokenize='trigram');
CREATE TRIGGER items_ai AFTER INSERT ON items BEGIN INSERT INTO items_fts(rowid, text) VALUES(new.rowid, new.text); END;
CREATE TRIGGER items_ad AFTER DELETE ON items BEGIN INSERT INTO items_fts(items_fts, rowid, text) VALUES('delete', old.rowid, old.text); END;
CREATE TRIGGER items_au AFTER UPDATE OF rowid, text ON items BEGIN
  INSERT INTO items_fts(items_fts, rowid, text) VALUES('delete', old.rowid, old.text);
  INSERT INTO items_fts(rowid, text) VALUES(new.rowid, new.text); END;
"""

KEYS = dict(zip("asdfghjklqwertyuiopzxcvbnm", (0, 1, 2, 3, 5, 4, 38, 40, 37, 12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 6, 7, 8, 9, 11, 45, 46)))


def typed(word):
    return [f"key {KEYS[c]} {c}" for c in word]


def typing(*words):
    """Every word typed and deleted again, a key every 40 ms or so."""
    return "\n".join(k + "\nwait 20" for w in words for k in typed(w) + ["key 51"] * len(w))


def screen(app, out, title, words, keep=""):
    """What is done in every list: to write in its field, and to go down it, through what is found for `keep`."""
    out[f"{title}: a letter, until it is on the screen (ms)"] = app.timed(title, HEAD, typed(words[0]) * 2)
    app.probe("\n".join(["key 51"] * len(words[0]) * 2) + "\nwait 300")
    out[f"{title}: CPU of {sum(map(len, words)) * 2} keys (ms)"] = app.cost(typing(*words))
    if keep:
        app.probe("\n".join(typed(keep)) + "\nwait 600")
    out[f"{title}: a row down, until it is on the screen (ms)"] = app.timed(title, LIST, ["key 125"] * 12)
    out[f"{title}: CPU of 100 rows down (ms)"] = app.cost("burst 100 16 key 125")


def born(app):
    return float(re.search(r"ready [\d.]+ ms, born ([\d.]+)", app.probe("born " + app.panel)).group(1))


def first(app, out):
    """The first way through the apps and the emoji. Then once more after a while: nacoo keeps the icon of an app that came out the
    same twice. What comes after this is what a program costs that was used before."""
    for turn in range(2):
        app.probe(app.show + "\nwait 1200")
        app.front("the first rows")
        apps = app.cost("burst 100 16 key 125")
        app.hide()
        app.go("search-emoji")
        emoji = app.cost("burst 100 16 key 125")
        app.hide()
        if not turn:
            out["launcher: CPU of 100 rows down, the first time (ms)"] = apps
            out["emoji: CPU of 100 rows down, the first time (ms)"] = emoji
            time.sleep(11)


def long(app, out):
    """The same use again and again in one program that is not started anew: what it takes and costs then, against the first times."""
    app.stop()
    time.sleep(0.5)
    app.open()
    app.probe("wait 1200")
    app.hide()
    app.rest()
    out["long use: memory hidden, before it (MB)"] = app.memory()[0]
    screens = [(app.show, "safari")] + [(f"open {app.scheme}://command/{s}", w) for s, w in
                                        (("clipboard-history", "budget"), ("search-emoji", "heart"), ("search-files", "report"))]
    # The next screen comes over the one before. All of it is one message, as each takes the probe a moment.
    once = "\n".join(f"{go}\nwait 150\n{typing(word)}\nburst 40 8 key 125\nwait 50" for go, word in screens)
    costs = []
    for i in range(TIMES):
        a = app.cpu()
        app.probe(once)
        if not i:
            app.front("all screens")
        app.hide()
        costs.append(app.cpu() - a)
        if i in (0, TIMES - 1):
            app.rest()
            out[f"long use: memory hidden, after {i + 1} times all screens (MB)"] = app.memory()[0]
    out["long use: CPU of all screens once, the 2nd to 4th time (ms)"] = statistics.mean(costs[1:4])
    out[f"long use: CPU of all screens once, the last 3 of {TIMES} times (ms)"] = statistics.mean(costs[-3:])
    a = app.cpu()
    subprocess.run(["osascript", "-l", "JavaScript", "-e", COPY, app.env["NACOO_BOARD"]] + shots(), check=True)
    app.rest()
    out[f"long use: CPU to keep {SHOTS} screenshots of 3840 × 2160 (ms)"] = app.cpu() - a
    out[f"long use: memory hidden, after {SHOTS} screenshots (MB)"] = app.memory()[0]
    app.go("clipboard-history")
    out[f"long use: CPU to look through the {SHOTS} screenshots (ms)"] = app.cost(f"burst {SHOTS} 100 key 125")
    out[f"long use: memory with the {SHOTS} screenshots looked through (MB)"] = app.memory()[0]
    app.hide()
    app.rest()
    time.sleep(5)
    out["long use: memory hidden, after all of it (MB)"], out["long use: memory, most (MB)"] = app.memory()
    a = app.cpu()
    time.sleep(8)
    out["long use: CPU of 10 s hidden, after all of it (ms)"] = (app.cpu() - a) * 10 / 8


def run(app, only, once):
    out, wants = {}, lambda s: not only or s in only
    app.window = 0
    app.start()
    try:
        app.probe("wait 1200")
        out["start, the first with new data: until the launcher is on the screen (ms)"] = born(app)
        app.rest()
        first(app, out)
        app.stop()
        time.sleep(0.5)
        app.open()
        app.probe("wait 1200")
        app.front("the start")
        out["start: until the launcher is on the screen (ms)"] = born(app)
        app.rest()
        out["start: CPU, with 20,000 files read and 1,000 clips (ms)"] = app.cpu()
        out["memory: launcher open (MB)"] = app.memory()[0]
        if wants("idle"):
            a, w = app.cpu(), server()
            time.sleep(8)
            out["idle: CPU of 10 s with the launcher open (ms)"] = (app.cpu() - a) * 10 / 8
            out["idle: the window server meanwhile (ms)"] = (server() - w) * 10 / 8
        if wants("launcher"):
            app.probe("back gray 128")
            app.hide()
            out["launcher: from the shortcut to the screen (ms)"] = app.timed("summon", ALL, [app.show] * 8, "key 53")
            app.hide()
            out["launcher: CPU of 20 times open and close (ms)"] = app.cost("\n".join([app.show, "wait 60", "key 53", "wait 40"] * 20))
            app.hide()
            app.probe(app.show + "\nwait 500")
            app.front("typing")
            screen(app, out, "launcher", ["safari", "terminal", "settings"])
            app.probe("wait 100")
            out["launcher: CPU of 10 times ⌘K and back (ms)"] = app.cost("\n".join(["key 40 k cmd", "wait 60", "key 53", "wait 60"] * 10))
            app.hide()
        for scene, command, title, words, keep in (
                ("clips", "clipboard-history", "clipboard, 1,000 entries", ["budget", "recipe", "number"], ""),
                ("emoji", "search-emoji", "emoji", ["heart", "smile", "flag"], ""),
                ("files", "search-files", "files, 20,000", ["report", "invoice", "summary"], "report")):
            if wants(scene):
                app.hide()
                app.go(command)
                screen(app, out, title, words, keep)
                if scene == "clips":
                    out["memory: clipboard history open (MB)"] = app.memory()[0]
        app.hide()
        if wants("settings"):
            before = app.cpu()
            at = float(re.search(r"now ([\d.]+)", app.probe(f"now\nopen {app.scheme}://settings/general\nwait 1200")).group(1))
            b, started = map(float, re.search(r"born ([\d.]+) ms, started ([\d.]+)", app.probe("born", "settings")).groups())
            out["settings: until the window is on the screen (ms)"] = (started - at) * 1000 + b
            app.rest()
            out["settings: CPU to open them (ms)"] = app.cpu() - before
            out["settings: CPU to go through 11 pages (ms)"] = app.cost("\n".join(f"open {app.scheme}://settings/{p}\nwait 250" for p in PAGES))
            both = [p for p in tree(app.pid) if p != app.pid and os.path.realpath(app.program) == os.path.realpath(name(p))]
            if not both:
                sys.exit(f"{app.name}: no process for the settings")
            out["settings: memory of their process (MB)"] = usage(both[0])[1]
            app.probe("key 13 w cmd\nwait 200", "settings")
            for p in both:
                if name(p):
                    os.kill(p, 15)
        app.probe("back off\nwait 1500")
        app.hide()
        app.rest()
        out["memory: hidden, after all of it (MB)"], out["memory: most, of the program itself (MB)"] = app.memory()
        if wants("idle"):
            a = app.cpu()
            time.sleep(8)
            out["idle: CPU of 10 s hidden (ms)"] = (app.cpu() - a) * 10 / 8
        out["the window server while keys were pressed (ms)"] = app.window
        if once and wants("long"):
            long(app, out)
    finally:
        app.stop()
    out["size: the program file (MB)"] = os.path.getsize(app.program) / 1048576
    return out


def name(pid):
    return subprocess.run(["ps", "-o", "comm=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()


rounds, apps, only, raw = int(sys.argv[1]), [], [], None
for a in sys.argv[2:]:
    k, v = a.split("=", 1)
    if k == "only":
        only = v.split(",")
    elif k == "json":
        raw = v
    else:
        apps.append(App(k, os.path.abspath(v)))
got = {a.name: [] for a in apps}
if raw and os.path.exists(raw):
    got = json.load(open(raw))
done = len(got[apps[0].name])
for i in range(done, done + rounds):
    # Another one goes first each round: what comes first gets through some scenes with a fifth less CPU.
    for a in apps[i % len(apps):] + apps[:i % len(apps)]:
        got[a.name].append(run(a, only, not i))
if raw:
    with open(raw, "w") as f:
        json.dump(got, f, indent=1)
print("| |" + "".join(f" {a.name} |" for a in apps))
print("|---|" + "---:|" * len(apps))
for key in got[apps[0].name][0]:
    print(f"| {key} |" + "".join(f" {statistics.median(r[key] for r in got[a.name] if key in r):.1f} |" for a in apps))
