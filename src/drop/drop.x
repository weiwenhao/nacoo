mod drop

// drop.x: a menu that drops from a control of the settings, the system's own (drop_darwin.x) or drawn over the page (drop_linux.x).
// `ask` offers `lines`, one on a line: '-' is a rule, and after a tab comes an icon. `own_line` is checked and lies over the control at
// `left` and `top` of a window `wide_most` by `high_most`. `then` gets the line that was chosen, and is not called when none was.
