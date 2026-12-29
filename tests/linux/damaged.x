// damaged.x: what files that are damaged or mean harm do to the layer for Linux: nothing. For tests/linux/test.sh; not to be run by itself
import libc
import nacoo.src.mac
import nacoo.src.str

fn next(int kind):(int, string) {
    for true {
        var e = mac.next()
        if e[0] == kind { return (e[1], e[2]) }
        if e[0] == mac.NONE { libc.usleep(1000) }
    }
    return (0, '')
}

fn name_of(string path):string {
    var i = path.len()
    for i > 0 && path[i - 1] != 47 {
        i -= 1
    }
    return str.sub(path, i, path.len())
}

// `pictures` and files: which of them have a picture. As the lists show them, so on the thread with its small stack.
// `icons` and names: whether the theme has them. `trash` and files: whether they went there. `apps`: those there are.
fn main() {
    str.start()
    mac.app(1)
    var what = mac.argument(1)
    var i = 2
    for mac.argument(i).len() > 0 {
        var a = mac.argument(i)
        i += 1
        if what == 'pictures' {
            mac.thumb(a, 128.0, 128.0, true)
            println(name_of(a), next(mac.READY)[0])
            mac.room_free(mac.thumb_take(a)[1].rgba)
        } else if what == 'trash' {
            var ok = mac.trash(a)
            println(ok, mac.why())
        } else { println(a, mac.icon(str.cat(':', a), 16.0).rgba != null) }
    }
    if what != 'apps' { return }
    mac.scan('')
    next(mac.APPS)
    var all = str.split(str.trim(mac.apps()), 10)
    i = 0
    for i < all.len() {
        println(str.split(all[i], 9)[3])
        i += 1
    }
}
