#!target windows
mod mac

// windows_panes.x: the pages of the system's settings, which the system documents but does not list. PAGES, data/windows_panes.tsv, has for
// each what follows ms-settings:, its name in English and in Chinese, and other words for it
import nacoo.src.str

fn put_panes(ptr<str.buf_t> o) {
    var chinese = in_chinese()
    var lines = str.split(PAGES, 10)
    for line in lines {
        var f = str.split(line, 9)
        if f.len() == 4 {
            o.add('p\t')
            o.add(PANES)
            o.add(f[0])
            o.byte(9)
            o.add(chinese ? f[2] : f[1])
            o.byte(9)
            o.add(f[0])
            o.add('\t\t')
            o.add(chinese ? f[1] : f[2])
            o.byte(9)
            for i in 0..f[3].len() { o.byte(f[3][i] == 44 ? 31 : f[3][i] as int) }
            o.add('\t0\t')
            o.add(PANES)
            o.add(f[0])
            o.byte(10)
        }
        f.deinit()
    }
    lines.deinit()
}
