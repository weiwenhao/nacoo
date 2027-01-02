#!target linux, windows
mod mac

// own_events.x: room for pixels, and the events for `next`
import allocator as ac
import libc
import nacoo.src.str

// Nothing is kept for the turn, and pixels are the heap's: what takes more than 128 KB goes back to the system as soon as it is free.
pub fn pool():anyptr { return null }
pub fn drain(anyptr p) {}
pub fn free(anyptr p) { libc.free(p) }
pub fn room(u64 n):anyptr { return libc.calloc(n, 1) }
pub fn room_free(anyptr p) { libc.free(p) }

type event_t = struct {
    int kind
    int value
    string text
}

vec<event_t> events = []
int taken = 0

fn post(int kind, int value, string text) {
    if events.cap() == 0 { events = vec<event_t>.alloc(&ac.heap, event_t{text: ''}, 0) }
    events.push(event_t{kind: kind, value: value, text: str.keep(text)})
}

pub fn next():(int, int, string) {
    if taken == events.len() {
        str.clear<event_t>(&events)
        taken = 0
        look_at_sources()
        if events.len() == 0 { return (0, 0, '') }
    }
    var e = &events[taken]
    taken += 1
    var text = str.at(e.text.ref(), e.text.len())
    str.drop(&e.text)
    return (e.kind, e.value, text)
}

fn env_or(string name, string usual):string {
    var v = env(name)
    if v.len() == 0 { return usual }
    return v
}

