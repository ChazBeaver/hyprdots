-- Personal keybindings layered over Omarchy Quattro defaults.

-- System actions.
o.bind("SUPER + N", "Network speed test", { panel = "omarchy.speedtest" })
o.bind("SUPER + R", "Restart Omarchy Shell", "omarchy restart shell")
hl.unbind("SUPER + ALT + CTRL + H")
o.bind("SUPER + ALT + CTRL + H", "Suspend System", "systemctl suspend")
o.bind("SUPER + ALT + CTRL + P", "Power Off System", "systemctl poweroff")

-- Omarchy 4.5.0 gave SUPER + CTRL + N to Network and left nightlight unbound.
o.bind_toggle("SUPER + CTRL + ALT + N", "Toggle nightlight", "nightlight")

-- Replace Omarchy's legacy weather notification with Meteobar's panel.
hl.unbind("SUPER + CTRL + ALT + W")
o.bind("SUPER + CTRL + ALT + W", "Toggle Meteobar", "omarchy-shell shell toggle chaz-weather")

-- Time notification with a 12-hour clock (Omarchy's default shows 24-hour time).
hl.unbind("SUPER + CTRL + ALT + T")
o.bind("SUPER + CTRL + ALT + T", "Show time", "hypr-notification-time")

-- Theme menu uses a personal modifier chord.
hl.unbind("SUPER + SHIFT + CTRL + SPACE")
o.bind("SUPER + ALT + CTRL + SPACE", "Theme menu", "omarchy-menu toggle theme")

-- Focused-display brightness via Quattro's native hardware abstraction.
hl.unbind("SUPER + CTRL + UP")
o.bind("SUPER + CTRL + UP", "Brightness up", "omarchy brightness display +20%")
hl.unbind("SUPER + CTRL + DOWN")
o.bind("SUPER + CTRL + DOWN", "Brightness down", "omarchy brightness display 20%-")

-- Personal visual-mode cycle replaces Quattro's focused-window transparency toggle.
hl.unbind("SUPER + BACKSPACE")
o.bind("SUPER + BACKSPACE", "Cycle visual mode", "hypr-opacity-cycle")

-- Adjacent workspace and group navigation.
hl.unbind("SUPER + comma")
o.bind("SUPER + comma", "Workspace left", hl.dsp.focus({ workspace = "-1" }))
hl.unbind("SUPER + PERIOD")
o.bind("SUPER + PERIOD", "Workspace right", hl.dsp.focus({ workspace = "+1" }))

hl.unbind("SUPER + SHIFT + comma")
o.bind("SUPER + SHIFT + comma", "Move window one workspace left", hl.dsp.window.move({ workspace = "-1" }))
hl.unbind("SUPER + SHIFT + PERIOD")
o.bind("SUPER + SHIFT + PERIOD", "Move window one workspace right", hl.dsp.window.move({ workspace = "+1" }))

hl.unbind("SUPER + ALT + comma")
o.bind("SUPER + ALT + comma", "Previous grouped window", hl.dsp.group.prev())
hl.unbind("SUPER + ALT + PERIOD")
o.bind("SUPER + ALT + PERIOD", "Next grouped window", hl.dsp.group.next())

-- hl.unbind matches Omarchy's modifier order, so keep it as written there.
hl.unbind("SUPER + CTRL + ALT + comma")
o.bind("SUPER + ALT + CTRL + comma", "Move grouped window left", hl.dsp.group.move_window({ forward = false }))
hl.unbind("SUPER + ALT + CTRL + PERIOD")
o.bind("SUPER + ALT + CTRL + PERIOD", "Move grouped window right", hl.dsp.group.move_window({ forward = true }))

-- Notification controls: Omarchy's comma modifier ladder, moved to apostrophe
-- because comma chords stay personal navigation.
hl.unbind("SUPER + CTRL + comma")
hl.unbind("SUPER + SHIFT + ALT + comma")
o.bind("SUPER + apostrophe", "Dismiss, invoke, or focus last notification", { ipc = "notifications.act" })
o.bind("SUPER + SHIFT + apostrophe", "Dismiss all notifications", { ipc = "notifications.dismissAll" })
o.bind("SUPER + CTRL + apostrophe", "Control notifications with the keyboard", { ipc = "notifications.keyboard" })
o.bind("SUPER + ALT + apostrophe", "Dismiss last notification", { ipc = "notifications.dismissOne" })
o.bind("SUPER + SHIFT + ALT + apostrophe", "Open notification history", { ipc = "notifications.showHistory" })
o.bind_toggle("SUPER + CTRL + ALT + apostrophe", "Toggle silencing notifications", "notification-silencing")

-- Applications and web apps.
-- KeePassXC, not 1Password: Omarchy's 1Password launcher on SUPER + SHIFT + /
-- gives way to a scaling reset, completing Omarchy's SUPER + / (scale up) and
-- SUPER + ALT + / (scale down) on the focused monitor. 1.25 suits the ASUS
-- MQ16FC; change it here if the usual monitor changes.
local slash = require("default.hypr.keyboard").key("SLASH")
hl.unbind("SUPER + SHIFT + " .. slash)
o.bind("SUPER + SHIFT + " .. slash, "Monitor scaling reset", "omarchy-hyprland-monitor-scaling 1.25")
hl.unbind("SUPER + ALT + SEMICOLON")
o.bind("SUPER + ALT + SEMICOLON", "Passwords", { launch = "keepassxc" })
-- LocalSend keeps SUPER + ALT + L; Omarchy's reverse layout cycle moves to SHIFT.
hl.unbind("SUPER + ALT + L")
o.bind("SUPER + ALT + L", "LocalSend", { launch = "localsend" })
o.bind("SUPER + SHIFT + L", "Cycle workspace layout back", "omarchy-hyprland-workspace-layout-toggle back")
o.bind("SUPER + ALT + M", "Music TUI", { tui = "cliamp", focus = true })
o.bind("SUPER + ALT + A", "Claude", { webapp = "https://claude.ai/new" })

hl.unbind("SUPER + SHIFT + E")
o.bind("SUPER + SHIFT + E", "Gmail", { webapp = "https://www.gmail.com" })
hl.unbind("SUPER + SHIFT + C")
o.bind("SUPER + SHIFT + C", "Google Calendar", { webapp = "https://calendar.google.com/calendar/" })

hl.unbind("SUPER + SHIFT + W")
o.bind("SUPER + SHIFT + W", "LibreOffice Writer", { launch = "libreoffice --writer" })
o.bind("SUPER + ALT + W", "Typora", { launch = "typora --enable-wayland-ime" })

hl.unbind("SUPER + SHIFT + D")
o.bind("SUPER + SHIFT + D", "Discord", { launch = "gtk-launch Discord" })

-- Notes: the note and todo functions and their directory belong to appdots;
-- these only place the windows. A new note opens in the scratchpad, replacing
-- Omarchy's Editor launcher on SUPER + SHIFT + N.
hl.unbind("SUPER + SHIFT + N")
o.bind("SUPER + SHIFT + N", "New note", hl.dsp.exec_cmd("ghostty -e zsh -ic note", { workspace = "special:scratchpad" }))
o.bind("SUPER + ALT + N", "To-do list", "ghostty -e zsh -ic todo")
o.bind("SUPER + ALT + D", "Docker", { tui = "lazydocker" })
o.bind("SUPER + ALT + Y", "Yazi tasks", [[ghostty -e yazi "$HOME/Documents/notes"]])
o.bind("SUPER + ALT + CTRL + Y", "Yazi projects", [[ghostty -e yazi "$HOME/Projects/home"]])
