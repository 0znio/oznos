-- Hyprland config (Lua). Converted from hyprland.conf.
-- https://wiki.hypr.land/Configuring/Start/

----------------
-- MONITORS
----------------

hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})

----------------
-- AUTOSTART
----------------

hl.on("hyprland.start", function()
    -- Quickshell status bar (qs -c bar). The inline XDG_DATA_DIRS export lets
    -- DesktopEntries resolve taskbar app icons / icon themes — the session leaves
    -- that variable empty otherwise.
    hl.exec_cmd("sh -c 'export XDG_DATA_DIRS=/usr/local/share:/usr/share:$HOME/.local/share; exec qs -c bar'")
    -- notifications are served by the Quickshell bar itself (Notifications.qml);
    -- only one process may own org.freedesktop.Notifications, so no daemon here.
    hl.exec_cmd("awww-daemon")
    -- no arg: reads the saved path from ~/.cache/current_wallpaper itself (passing that
    -- path as an image arg was wrong — the cache file is a text pointer, not an image)
    hl.exec_cmd("$HOME/.config/hypr/scripts/set-wallpaper.sh")
    hl.exec_cmd("qs -c wallpaper") -- quickshell wallpaper carousel (SUPER+SHIFT+W)
    -- Idle daemon + lock-screen background, both driven by the Quickshell Settings panel
    -- (Lock & Idle section). These regenerate hypridle.conf / hyprlock.conf from settings.json.
    hl.exec_cmd("$HOME/.config/hypr/scripts/idle-apply.sh")
    hl.exec_cmd("$HOME/.config/hypr/scripts/hyprlock-bg.sh")
    -- re-enabled: quickshell's BluetoothPopup has no BlueZ pairing agent of its own, so
    -- devices never had anyone to confirm pairing with — blueman-applet supplies the GTK
    -- confirmation-dialog agent (its tray icon is a minor tradeoff for working pairing)
    hl.exec_cmd("blueman-applet")
    hl.exec_cmd("udiskie --no-automount --smart-tray")
    hl.exec_cmd("wl-paste --type text --watch cliphist store")
    hl.exec_cmd("wl-paste --type image --watch cliphist store")
    hl.exec_cmd("/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1")
    hl.exec_cmd("hyprctl setcursor Bibata-Modern-Ice 24")
    hl.exec_cmd("gsettings set org.gnome.desktop.interface cursor-theme 'Bibata-Modern-Ice'")
    hl.exec_cmd("gsettings set org.gnome.desktop.interface cursor-size 24")
end)

----------------------------
-- ENVIRONMENT VARIABLES
----------------------------

hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("XCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("XCURSOR_SIZE", "24")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")
hl.env("XDG_SESSION_DESKTOP", "Hyprland")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("QT_AUTO_SCREEN_SCALE_FACTOR", "1")
hl.env("MOZ_ENABLE_WAYLAND", "1")
hl.env("GDK_SCALE", "1")

--------------------
-- LOOK AND FEEL
--------------------

hl.config({
    general = {
        gaps_in  = 4,
        gaps_out = 6,

        -- border_size and col.* are owned by the generated theme.lua, which is
        -- required at the bottom of this file. Setting them here too would mean
        -- two sources of truth, and whichever ran last would win silently.
        -- Change them in Settings -> Themes -> Window borders.

        resize_on_border = true,
        allow_tearing    = false,

        layout = "dwindle",
    },

    decoration = {
        rounding = 10,

        active_opacity   = 1.0,
        inactive_opacity = 0.90,

        blur = {
            enabled  = true,
            size     = 8,
            passes   = 2,
            vibrancy = 0.1696,
        },
    },

    animations = {
        enabled = true,
    },
})

----------------
-- LAYER RULES
----------------

hl.layer_rule({ name = "rofi-blur",         match = { namespace = "rofi" }, blur = true })
hl.layer_rule({ name = "rofi-alpha",        match = { namespace = "rofi" }, ignore_alpha = 0.2 })

-- Quickshell wallpaper picker - frosted glass backdrop
hl.layer_rule({ name = "wallpaper-picker-blur",  match = { namespace = "wallpaper-picker" }, blur = true })
hl.layer_rule({ name = "wallpaper-picker-alpha", match = { namespace = "wallpaper-picker" }, ignore_alpha = 0.2 })

-- Quickshell bar popups (control center, app launcher, power menu, keybindings)
-- - frosted glass backdrop so the dimmed scrim blurs the screen behind it.
hl.layer_rule({ name = "bar-popup-blur",  match = { namespace = "quickshell-bar-popup" }, blur = true })
hl.layer_rule({ name = "bar-popup-alpha", match = { namespace = "quickshell-bar-popup" }, ignore_alpha = 0.1 })

-- Quickshell dashboard sidebar — frosted glass, but NO Hyprland layer animation:
-- the surface fills the screen and `layersIn = slide down` would slide the whole
-- surface downward while the QML card slides in from the left, reading as a diagonal
-- corner entrance. Disabling the layer animation lets the QML drive a clean
-- horizontal slide from the edge.
hl.layer_rule({ name = "sidebar-blur",   match = { namespace = "quickshell-sidebar" }, blur = true })
hl.layer_rule({ name = "sidebar-alpha",  match = { namespace = "quickshell-sidebar" }, ignore_alpha = 0.1 })
hl.layer_rule({ name = "sidebar-no-anim", match = { namespace = "quickshell-sidebar" }, animation = "none" })

----------------
-- ANIMATIONS
----------------

hl.curve("md3_decel",  { type = "bezier", points = { { 0.05, 0.7 }, { 0.1, 1 } } })
hl.curve("md3_accel",  { type = "bezier", points = { { 0.3, 0 },    { 0.8, 0.15 } } })
hl.curve("overshot",   { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.1 } } })
hl.curve("menu_decel", { type = "bezier", points = { { 0.1, 1 },    { 0, 1 } } })

hl.animation({ leaf = "windows",     enabled = true, speed = 4, bezier = "md3_decel", style = "popin 70%" })
hl.animation({ leaf = "windowsIn",   enabled = true, speed = 4, bezier = "md3_decel", style = "popin 70%" })
hl.animation({ leaf = "windowsOut",  enabled = true, speed = 4, bezier = "md3_accel", style = "popin 70%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3, bezier = "md3_accel" })

hl.animation({ leaf = "layersIn",  enabled = true, speed = 3, bezier = "menu_decel", style = "slide down" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 2, bezier = "menu_decel", style = "slide up" })

hl.animation({ leaf = "workspaces", enabled = true, speed = 5, bezier = "overshot", style = "slidefade" })

hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 6, bezier = "md3_decel", style = "slidefadevert" })

hl.animation({ leaf = "fade", enabled = true, speed = 5, bezier = "md3_decel" })

----------------
-- LAYOUTS
----------------

hl.config({
    dwindle = {
        -- pseudotile config option was removed in Hyprland 0.55 — it was a no-op.
        -- Pseudotile is now per-window only: use the `pseudo` dispatcher or a window rule.
        preserve_split = true,
    },

    master = {
        new_status = "master",
    },
})

----------------
-- MISC
----------------

hl.config({
    misc = {
        vrr                      = 0,
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        force_default_wallpaper  = 0,
        mouse_move_enables_dpms  = false,
        focus_on_activate        = false,

        -- A keypress must be able to wake the display. With this false AND
        -- mouse_move_enables_dpms false, nothing can undo a DPMS blank from
        -- inside Hyprland — the screen stays dark until a hard restart.
        key_press_enables_dpms = true,

        -- If hyprlock dies while the session is locked (it does, on NVIDIA
        -- resume — see hyprlock.cpp:414 "Disconnected from pollfd id 0"),
        -- Hyprland is left locked with no lock client: the "lockdead" screen,
        -- unrecoverable without a reboot. This lets a fresh hyprlock re-attach
        -- to the existing session lock instead.
        allow_session_lock_restore = true,
    },

    xwayland = {
        force_zero_scaling = true,
    },

    cursor = {
        no_hardware_cursors = true,
    },
})

----------------
-- INPUT
----------------

hl.config({
    input = {
        kb_layout    = "us",
        follow_mouse = 1,

        touchpad = {
            natural_scroll = false,
        },

        sensitivity    = 0,
        force_no_accel = true,
    },
})

hl.gesture({
    fingers   = 3,
    direction = "horizontal",
    action    = "workspace",
})

hl.device({
    name        = "epic mouse V1",
    sensitivity = -0.5,
})

--------------------
-- SOURCED FILES
--------------------

require("keybindings")
require("windowrules")
require("nvidia")

pcall(require, "theme")   -- generated window-border colours
