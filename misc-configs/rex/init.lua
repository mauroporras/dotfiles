-- Migrated from Ghostty (~/.config/ghostty/config).
-- cmd+y is left out on purpose, to keep Rex's own default on it.

-- The cmd+k pane focus binding below overrides Rex's session picker default,
-- matching the old Ghostty split navigation, so the picker moves here.
rex.bind("cmd+`", "session.switch")

rex.bind("cmd+e", "client.scroll.lines", { count = 1 })

rex.bind("home", "client.scroll.top")
rex.bind("end", "client.scroll.bottom")

rex.bind("shift+cmd+r", "com.superlogical.terminal.clear")

rex.bind("ctrl+shift+,", "client.tab.move", { direction = "backward" })
rex.bind("ctrl+shift+.", "client.tab.move", { direction = "forward" })

rex.bind("shift+cmd+h", "pane.split", { direction = "left" })
rex.bind("shift+cmd+j", "pane.split", { direction = "down" })
rex.bind("shift+cmd+k", "pane.split", { direction = "up" })
rex.bind("shift+cmd+l", "pane.split", { direction = "right" })

rex.bind("cmd+h", "pane.focus", { direction = "left" })
rex.bind("cmd+j", "pane.focus", { direction = "down" })
rex.bind("cmd+k", "pane.focus", { direction = "up" })
rex.bind("cmd+l", "pane.focus", { direction = "right" })

rex.bind("ctrl+cmd+enter", "pane.zoom")

rex.bind("shift+cmd+-", "client.font.decrease")
rex.bind("shift+cmd+0", "client.font.reset")
