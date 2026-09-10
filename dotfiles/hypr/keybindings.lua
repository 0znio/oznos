----------------
-- KEYBINDINGS
----------------
--
-- Every bind carries description = "<Category>|<Action>". That single string is the
-- source of truth for the SUPER+H cheat-sheet and help.sh, both of which read it back
-- out of `hyprctl binds -j` rather than re-parsing this file.
--
-- The four `local` lines below are rewritten in place by scripts/default-apps.sh when
-- a default app is picked in the Quickshell Settings panel — keep them one per line in
-- the form `local name = "value"`.

local terminal    = "kitty"
local fileManager = "nautilus --new-window"
local browser     = "/opt/zen-browser-bin/zen-bin"
local mainMod     = "SUPER"

local function d(cat, action)
    return { description = cat .. "|" .. action }
end

local function merge(cat, action, opts)
    local o = { description = cat .. "|" .. action }
    for k, v in pairs(opts) do o[k] = v end
    return o
end

-- Basic
hl.bind(mainMod .. " + return",    hl.dsp.exec_cmd(terminal),    d("Basic", "Terminal"))
hl.bind(mainMod .. " + Q",         hl.dsp.window.close(),        d("Basic", "Close window"))
hl.bind(mainMod .. " + F",         hl.dsp.exec_cmd(fileManager), d("Basic", "File manager"))
hl.bind(mainMod .. " + B",         hl.dsp.exec_cmd(browser),     d("Basic", "Browser"))
hl.bind(mainMod .. " + L",         hl.dsp.exec_cmd("hyprlock"),  d("Basic", "Lock screen"))
hl.bind(mainMod .. " + T",         hl.dsp.window.float({ action = "toggle" }), d("Basic", "Toggle floating"))

-- App launcher / keybindings / power menu — now Quickshell (rofi kept as fallback).
hl.bind(mainMod .. " + H",         hl.dsp.global("quickshell:keybindings"), d("Basic", "Keybindings cheat-sheet"))
hl.bind(mainMod .. " + A",         hl.dsp.global("quickshell:appLauncher"), d("Basic", "App launcher"))
hl.bind(mainMod .. " + Backspace", hl.dsp.global("quickshell:powerMenu"),   d("Basic", "Power menu"))

-- Dashboard sidebar (music / calendar / pomodoro / tasks); also openable from the
-- bar's dashboard pill. On SUPER+N (was swapnext, repointed below).
hl.bind(mainMod .. " + N",         hl.dsp.global("quickshell:sidebar"),  d("Basic", "Dashboard sidebar"))

-- Bar settings (also openable from the Control Center "Settings" row).
hl.bind(mainMod .. " + W",         hl.dsp.global("quickshell:settings"), d("Basic", "Bar settings"))
hl.bind(mainMod .. " + M",         hl.dsp.exec_cmd("~/.config/eww/dashboard/launch_dashboard"), d("Basic", "Eww dashboard"))

-- Screenshot tool — Quickshell island (Window / Full screen / Selection) → result card
hl.bind(mainMod .. " + Print",     hl.dsp.global("quickshell:screenshot"), d("Basic", "Screenshot"))

hl.bind(mainMod .. " + SHIFT + W", hl.dsp.exec_cmd("qs -c wallpaper ipc call picker toggle"), d("Basic", "Wallpaper picker"))

-- Restart the bar with a graceful SIGTERM (NOT `qs kill` — the IPC-exit path
-- aborts during teardown, leaving a crash report and sometimes a duplicate
-- instance). The anchored pattern matches only the bar process, never the
-- wallpaper carousel (`qs -c wallpaper`) nor this launching shell.
hl.bind("CTRL + ALT + W", hl.dsp.exec_cmd(
    "sh -c 'pkill -TERM -f \"^qs -c bar\"; sleep 0.4; export XDG_DATA_DIRS=/usr/local/share:/usr/share:$HOME/.local/share; exec qs -c bar'"),
    d("Basic", "Restart bar"))

-- SUPER + Space toggles the Quickshell Control Center.
hl.bind(mainMod .. " + space", hl.dsp.global("quickshell:toggleControlCenter"), d("Basic", "Control Center"))

-- Window mgmt
hl.bind(mainMod .. " + P",         hl.dsp.window.pseudo(),        d("Window mgmt", "Toggle pseudotile"))
hl.bind(mainMod .. " + J",         hl.dsp.layout("togglesplit"),  d("Window mgmt", "Toggle split direction"))
hl.bind(mainMod .. " + V",         hl.dsp.window.float({ action = "toggle" }), d("Window mgmt", "Toggle floating"))
hl.bind(mainMod .. " + G",         hl.dsp.group.toggle(),         d("Window mgmt", "Toggle group"))
hl.bind(mainMod .. " + tab",       hl.dsp.group.next(),           d("Window mgmt", "Next window in group"))
hl.bind(mainMod .. " + SHIFT + G", hl.dsp.window.move({ out_of_group = true }), d("Window mgmt", "Move out of group"))

-- SUPER+N now opens the dashboard sidebar (see above). swapnext moved to SUPER+SHIFT+N.
hl.bind(mainMod .. " + SHIFT + N", hl.dsp.window.swap({ other = "next" }), d("Window mgmt", "Swap with next window"))
-- NOTE: the .conf had a second bind on this same key (swapactiveworkspaces, 0 1) that
-- could never fire — the swapnext bind above always won. Kept here, disabled, for reference:
-- hl.bind(mainMod .. " + SHIFT + N", hl.dsp.workspace.swap_monitors({ monitor1 = 0, monitor2 = 1 }))

hl.bind(mainMod .. " + SHIFT + P", hl.dsp.window.pin(), d("Window mgmt", "Pin window"))
hl.bind(mainMod .. " + E",         hl.dsp.window.fullscreen({ mode = "maximized" }), d("Window mgmt", "Maximize"))

-- Monitor controls
hl.bind(mainMod .. " + comma",          hl.dsp.focus({ monitor = "l" }),          d("Monitor controls", "Focus monitor left"))
hl.bind(mainMod .. " + period",         hl.dsp.focus({ monitor = "r" }),          d("Monitor controls", "Focus monitor right"))
hl.bind(mainMod .. " + SHIFT + comma",  hl.dsp.workspace.move({ monitor = "l" }), d("Monitor controls", "Move workspace to left monitor"))
hl.bind(mainMod .. " + SHIFT + period", hl.dsp.workspace.move({ monitor = "r" }), d("Monitor controls", "Move workspace to right monitor"))

-- Resize submap
hl.bind(mainMod .. " + R", hl.dsp.submap("resize"), d("Resize submap", "Enter resize mode"))
hl.define_submap("resize", function()
    hl.bind("right", hl.dsp.window.resize({ x = 30,  y = 0 }),   merge("Resize submap", "Grow horizontally",   { repeating = true }))
    hl.bind("left",  hl.dsp.window.resize({ x = -30, y = 0 }),   merge("Resize submap", "Shrink horizontally", { repeating = true }))
    hl.bind("up",    hl.dsp.window.resize({ x = 0,   y = -30 }), merge("Resize submap", "Shrink vertically",   { repeating = true }))
    hl.bind("down",  hl.dsp.window.resize({ x = 0,   y = 30 }),  merge("Resize submap", "Grow vertically",     { repeating = true }))
    hl.bind("escape", hl.dsp.submap("reset"), d("Resize submap", "Exit resize mode"))
    hl.bind("return", hl.dsp.submap("reset"), d("Resize submap", "Exit resize mode"))
end)

-- Quick apps
hl.bind(mainMod .. " + I",              hl.dsp.exec_cmd("firefox"),      d("Quick apps", "Firefox"))
hl.bind(mainMod .. " + C",              hl.dsp.exec_cmd("code"),         d("Quick apps", "VS Code"))
hl.bind(mainMod .. " + D",              hl.dsp.exec_cmd("discord"),      d("Quick apps", "Discord"))
hl.bind(mainMod .. " + SHIFT + C",      hl.dsp.exec_cmd("hyprpicker -a"), d("Quick apps", "Colour picker"))
hl.bind(mainMod .. " + SHIFT + Return", hl.dsp.exec_cmd(terminal, { float = true }), d("Quick apps", "Floating terminal"))
hl.bind(mainMod .. " + SHIFT + F",      hl.dsp.exec_cmd("thunar"),       d("Quick apps", "Thunar"))

-- Focus movement
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }),  d("Focus movement", "Focus left"))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }), d("Focus movement", "Focus right"))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }),    d("Focus movement", "Focus up"))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }),  d("Focus movement", "Focus down"))
hl.bind(mainMod .. " + h",     hl.dsp.focus({ direction = "left" }),  d("Focus movement", "Focus left"))
hl.bind(mainMod .. " + l",     hl.dsp.focus({ direction = "right" }), d("Focus movement", "Focus right"))
hl.bind(mainMod .. " + k",     hl.dsp.focus({ direction = "up" }),    d("Focus movement", "Focus up"))
hl.bind(mainMod .. " + j",     hl.dsp.focus({ direction = "down" }),  d("Focus movement", "Focus down"))

-- Move windows
hl.bind(mainMod .. " + SHIFT + h", hl.dsp.window.move({ direction = "left" }),  d("Move windows", "Move window left"))
hl.bind(mainMod .. " + SHIFT + l", hl.dsp.window.move({ direction = "right" }), d("Move windows", "Move window right"))
hl.bind(mainMod .. " + SHIFT + k", hl.dsp.window.move({ direction = "up" }),    d("Move windows", "Move window up"))
hl.bind(mainMod .. " + SHIFT + j", hl.dsp.window.move({ direction = "down" }),  d("Move windows", "Move window down"))

-- Workspaces direct + move active window to workspace
for i = 1, 10 do
    local key = i % 10 -- 10 maps to key 0
    hl.bind(mainMod .. " + " .. key,         hl.dsp.focus({ workspace = i }),       d("Workspaces", "Workspace " .. i))
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }), d("Workspaces", "Move window to workspace " .. i))
end

-- Workspaces relative
hl.bind(mainMod .. " + CTRL + left",  hl.dsp.focus({ workspace = "r-1" }), d("Workspaces", "Previous workspace"))
hl.bind(mainMod .. " + CTRL + right", hl.dsp.focus({ workspace = "r+1" }), d("Workspaces", "Next workspace"))

-- Special workspaces
hl.bind(mainMod .. " + S",                hl.dsp.workspace.toggle_special("magic"),                 d("Special workspaces", "Toggle scratchpad"))
hl.bind(mainMod .. " + SHIFT + S",        hl.dsp.window.move({ workspace = "special:magic" }),      d("Special workspaces", "Move window to scratchpad"))
hl.bind(mainMod .. " + ALT + S",          hl.dsp.workspace.toggle_special("terminal"),              d("Special workspaces", "Toggle terminal scratchpad"))
hl.bind(mainMod .. " + ALT + SHIFT + S",  hl.dsp.window.move({ workspace = "special:terminal" }),   d("Special workspaces", "Move window to terminal scratchpad"))
hl.bind(mainMod .. " + CTRL + S",         hl.dsp.workspace.toggle_special("files"),                 d("Special workspaces", "Toggle files scratchpad"))
hl.bind(mainMod .. " + CTRL + SHIFT + S", hl.dsp.window.move({ workspace = "special:files" }),      d("Special workspaces", "Move window to files scratchpad"))

-- Cycle workspaces
hl.bind("ALT + tab",                hl.dsp.focus({ workspace = "previous" }), d("Cycle workspaces", "Last workspace"))
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }),      d("Cycle workspaces", "Next workspace"))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }),      d("Cycle workspaces", "Previous workspace"))

-- Brightness
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("~/.config/hypr/scripts/brightnessControl.sh i"),
    merge("Brightness", "Brightness up",   { repeating = true, locked = true }))
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("~/.config/hypr/scripts/brightnessControl.sh d"),
    merge("Brightness", "Brightness down", { repeating = true, locked = true }))

-- Audio & media
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("~/.config/hypr/scripts/volumeControl.sh -o m"),
    merge("Audio & media", "Mute",        { locked = true }))
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("~/.config/hypr/scripts/volumeControl.sh -o d"),
    merge("Audio & media", "Volume down", { repeating = true, locked = true }))
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("~/.config/hypr/scripts/volumeControl.sh -o i"),
    merge("Audio & media", "Volume up",   { repeating = true, locked = true }))
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"),       merge("Audio & media", "Next track",     { locked = true }))
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"),   merge("Audio & media", "Previous track", { locked = true }))
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), merge("Audio & media", "Play / pause",   { locked = true }))

-- Notifications
hl.bind(mainMod .. " + grave",         hl.dsp.exec_cmd("dunstctl close"),       d("Notifications", "Dismiss notification"))
hl.bind(mainMod .. " + SHIFT + grave", hl.dsp.exec_cmd("dunstctl close-all"),   d("Notifications", "Dismiss all"))
hl.bind(mainMod .. " + CTRL + grave",  hl.dsp.exec_cmd("dunstctl history-pop"), d("Notifications", "Restore last notification"))

-- Mouse bindings
hl.bind(mainMod .. " + mouse:272",         hl.dsp.window.drag(),   merge("Mouse", "Drag window",          { mouse = true }))
hl.bind(mainMod .. " + mouse:273",         hl.dsp.window.resize(), merge("Mouse", "Resize window",        { mouse = true }))
hl.bind(mainMod .. " + SHIFT + mouse:272", hl.dsp.window.resize(), merge("Mouse", "Resize window (alt)",  { mouse = true }))

-- Emergency exit
hl.bind(mainMod .. " + SHIFT + CTRL + Q", hl.dsp.exit(), d("Emergency exit", "Exit Hyprland"))
