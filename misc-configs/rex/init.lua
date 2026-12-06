-- Migrated from Ghostty (~/.config/ghostty/config).

-- Custom Keybindings {{{

-- Use Cmd instead of Ctrl for terminal signals (more ergonomic on macOS)
-- Interrupt process (replaces Ctrl+C)
-- rex.bind("cmd+c", "com.superlogical.terminal.write", { data = "\3" })
-- Send EOF (replaces Ctrl+D)
-- rex.bind("cmd+d", "com.superlogical.terminal.write", { data = "\4" })
-- Suspend process (replaces Ctrl+Z)
-- rex.bind("cmd+z", "com.superlogical.terminal.write", { data = "\26" })

-- Send the classic control bytes, so these keys keep acting as CR, LF, Esc, and
-- Tab even in programs that turn on an enhanced keyboard protocol.
-- CR
rex.bind("ctrl+m", "com.superlogical.terminal.write", { data = "\r" })
-- LF
rex.bind("ctrl+j", "com.superlogical.terminal.write", { data = "\n" })
-- Esc
rex.bind("ctrl+[", "com.superlogical.terminal.write", { data = "\27" })
-- Tab
rex.bind("ctrl+i", "com.superlogical.terminal.write", { data = "\t" })

rex.bind("cmd+e", "client.scroll.lines", { count = 1 })
rex.bind("cmd+y", "client.scroll.lines", { count = -1 })

rex.bind("home", "client.scroll.top")
rex.bind("end", "client.scroll.bottom")

-- Press ctrl+l first, then this.
rex.bind("shift+cmd+r", "com.superlogical.terminal.clear")

rex.bind("shift+cmd+t", "client.quick_terminal.toggle")

rex.bind("ctrl+shift+,", "client.tab.move", { direction = "backward" })
rex.bind("ctrl+shift+.", "client.tab.move", { direction = "forward" })

-- Create splits
rex.bind("shift+cmd+h", "pane.split", { direction = "left" })
rex.bind("shift+cmd+j", "pane.split", { direction = "down" })
rex.bind("shift+cmd+k", "pane.split", { direction = "up" })
rex.bind("shift+cmd+l", "pane.split", { direction = "right" })

-- Move between splits
rex.bind("cmd+h", "pane.focus", { direction = "left" })
rex.bind("cmd+j", "pane.focus", { direction = "down" })
rex.bind("cmd+k", "pane.focus", { direction = "up" })
rex.bind("cmd+l", "pane.focus", { direction = "right" })

-- Resize splits
-- Wider steps sideways, as in Ghostty, since panes are wider than they are tall.
rex.bind("ctrl+cmd+h", "pane.resize", { direction = "left", amount = 10 })
rex.bind("ctrl+cmd+j", "pane.resize", { direction = "down", amount = 5 })
rex.bind("ctrl+cmd+k", "pane.resize", { direction = "up", amount = 5 })
rex.bind("ctrl+cmd+l", "pane.resize", { direction = "right", amount = 10 })
rex.bind("ctrl+cmd+=", "pane.balance")

rex.bind("ctrl+cmd+enter", "pane.zoom")

-- cmd+k above overrides Rex's session picker default, matching the old Ghostty
-- split navigation, so the picker moves here.
rex.bind("cmd+s", "session.switch")

-- Asymmetric: decrease is faster because you usually want to shrink quickly
-- to fit more content, but grow back gradually to find the right size.
-- Not possible in Rex yet: its font actions take no step size.
-- rex.bind("cmd+-", "client.font.decrease")
-- rex.bind("cmd+=", "client.font.increase")

rex.bind("shift+cmd+-", "client.font.decrease")
rex.bind("shift+cmd+0", "client.font.reset")

-- Esc+CR is what agent CLIs like Claude Code read as "insert a newline" rather
-- than "submit", since a plain shift+enter is indistinguishable from enter.
rex.bind("shift+enter", "com.superlogical.terminal.write", { data = "\27\r" })
-- }}}
