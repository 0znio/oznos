----------------
-- WINDOW RULES
----------------

-- Float rules
hl.window_rule({ name = "float-rofi",     match = { class = "^(rofi|Rofi)$" },      float = true })
hl.window_rule({ name = "float-waypaper", match = { class = "^(waypaper)$" },       float = true })
hl.window_rule({ name = "float-blueman",  match = { class = "^(blueman-manager)$" }, float = true })

-- Animation rule
hl.window_rule({ name = "no-anim-slurp", match = { class = "^(slurp)$" }, no_anim = true })

-- Position and size rules
hl.window_rule({
    name  = "blueman-geometry",
    match = { class = "^(blueman-manager)$" },
    center = true,
    size   = "800 600",
})

hl.window_rule({
    name   = "waybar-geometry",
    match  = { class = "^(Waybar)$" },
    float  = true,
    center = true,
    size   = "900 300",
})

hl.window_rule({
    name           = "brave-workspace",
    match          = { class = "^(brave-browser)$" },
    workspace      = "9 silent",
    suppress_event = "activate activatefocus maximize",
})

hl.window_rule({
    name           = "camoufox-workspace",
    match          = { class = "^(camoufox)$" },
    workspace      = "8 silent",
    suppress_event = "activate activatefocus maximize",
})
