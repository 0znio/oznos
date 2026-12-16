<div align="center">

# OznOS

**A Hyprland desktop for Arch that's actually pleasant to live in — and one script that sets the whole thing up.**

[![Arch Linux](https://img.shields.io/badge/Arch-Linux-1793D1?logo=arch-linux&logoColor=white)](https://archlinux.org)
[![Hyprland](https://img.shields.io/badge/Hyprland-Wayland-00AEEF)](https://hyprland.org)
[![Quickshell](https://img.shields.io/badge/Shell-Quickshell-8a63d2)](https://quickshell.outfoxxed.me)
[![Ko-fi](https://img.shields.io/badge/Support-Ko--fi-FF5E5B?logo=ko-fi&logoColor=white)](https://ko-fi.com/oznio)

![The OznOS desktop](assets/desktop.jpg)

</div>

---

I kept rebuilding the same Hyprland setup on every machine — the bar, the lock screen, the hundred little tweaks — and dragging dotfiles around never quite worked. Something always broke on the next install: the NVIDIA black screen, a missing AUR package, a config that assumed I'd already installed some tool.

So I stopped copying files and turned the whole thing into an installer. Run one script on a fresh Arch box and you get the desktop in the screenshots below — a bar you rearrange by dragging, a control center, a dashboard with a music player and an AI chat, a real lock screen, and defaults that just make sense. Then you build your own thing on top of it.

It's not a distro. It's my daily driver, packaged so you can have it in about ten minutes.

## A quick look

|  |  |
|---|---|
| ![Drag-to-arrange the bar](assets/settings.jpg) | ![Control Center](assets/control-center.jpg) |
| **Rearrange the bar by dragging** — every module is a pill you drop between zones, with a live preview | **Control Center** — Wi-Fi, Bluetooth, sound, brightness, battery and power modes |
| ![Dashboard sidebar](assets/sidebar.jpg) | ![Lock screen](assets/lockscreen.jpg) |
| **Dashboard** — music with an Android-style wavy progress line, calendar, pomodoro, tasks, AI | **Lock screen** — time, date, and the one stat you can't check while locked |
| ![Themes](assets/themes.jpg) | ![Notifications](assets/notifications.jpg) |
| **14 themes** — Catppuccin, Gruvbox, Nord, Tokyo Night, Dracula, Everforest, Rosé Pine and more, applied to the whole desktop | **Notifications** — served and drawn by the shell itself, so they match everything else |

<details>
<summary><b>More screenshots</b> — launcher, cheat-sheet, power menu, wallpaper picker</summary>

|  |  |
|---|---|
| ![App launcher](assets/applauncher.jpg) | ![Keybinding cheat-sheet](assets/keybindings.jpg) |
| **App launcher** (`SUPER + A`) — fuzzy search over real desktop entries | **Cheat-sheet** (`SUPER + H`) — generated from your live keybinds, never a stale list |
| ![Power menu](assets/powermenu.jpg) | ![Wallpaper picker](assets/wallpaper.jpg) |
| **Power menu** (`SUPER + Backspace`) | **Wallpaper picker** (`SUPER + Shift + W`) — a carousel over `~/Pictures/wallpapers` |
| ![System monitor](assets/system-monitor.jpg) | ![Notification centre](assets/notification-centre.jpg) |
| **System monitor** — hover the clock: CPU, memory and disk as rings, then one meter per GPU | **Notification centre** (`SUPER + Shift + N`) — history, per-app, with Do Not Disturb |

</details>

> **▶ Watch the two-minute tour:** _coming soon_ — `<add your YouTube link here>`

## What you get

Everything below is built on **[Quickshell](https://quickshell.outfoxxed.me)** and configured live from the desktop itself — no hunting through config files to change a colour.

**The bar.** Top or bottom edge, three layouts (spread across the screen, a floating centred island, or a vertical sidebar). Every module is a pill you can **drag between zones, reorder, or hide** from a Settings tab — with a little live preview of the bar while you do it. Workspaces, a taskbar that shows real app icons, the system tray, battery, and a clock. Hover the clock and you get a system monitor: CPU, memory and disk as rings, then a horizontal meter for **every** GPU — a hybrid laptop shows both, tagged iGPU and dGPU, so you can see which one is actually doing the work.

**Themes.** Fourteen palettes — OznOS Dark and Light, Catppuccin (Mocha, Macchiato, Latte), Dracula, Decay, Tokyo Night, Gruvbox (dark and light), Nord, Everforest, Rosé Pine and a hueless Monochrome. Picking one recolours **the whole desktop**, not just the bar: the shell, the lock screen, your terminal, window borders, and GTK and Qt applications.

That last part is the bit most rices skip. A theme is regenerated out to `hyprlock.conf`, Hyprland's border colours, `kitty/theme.conf`, `gtk-3.0`/`gtk-4.0` and `qt6ct`, so the file manager and your dialogs match the bar instead of looking like a stock Arch install.

You can also run **different themes on different surfaces** — a dark bar with a light Settings window, say. Bar, panels, Settings, lock screen, notifications and the terminal each take an optional override; leave one on *Follow system* and it tracks the global choice.

**Window borders are their own setting**, not a slice of the theme. They sit next to your actual work all day, and wanting Gruvbox everywhere but a hot-pink focus ring is a perfectly reasonable taste that one theme colour can't express — so focused colour, unfocused colour and thickness each have their own control, defaulting to "follow theme".

**Settings has a search box** — type "dpms", "blur", "border" or "api key" and it points you at the page that owns it.

**A Palette tab** gives you every colour by hand. The seventeen semantic slots (surfaces, the text ramp, the accent, seven hues) plus a per-module list, so you can pin the clock without moving the battery — eleven modules share seven hues by default, and pinning a module breaks it out of its hue. Edits apply live and export to kitty, GTK and Qt like everything else.

Adding your own is one entry in `themes.json`: seventeen colour slots, and every module, popup and gauge derives from them. There is no per-module colour list to keep up to date.

**Notifications.** The shell *is* the notification server — it owns `org.freedesktop.Notifications` directly rather than shipping a second daemon. Toasts are drawn by the same code as everything else, so they follow your theme, honour urgency (critical ones stay until you dismiss them), and support actions and inline images. The **Alerts** tab in the dashboard is the history, with Do Not Disturb and a per-notification dismiss. `SUPER + Shift + N` opens it.

**Control Center** (`SUPER + Space`). The quick-settings panel: Wi-Fi and Bluetooth with real device lists, volume and brightness sliders, battery and power-profile modes. One click, everything's there.

**Dashboard sidebar** (`SUPER + N`). A drawer with a music player (anything MPRIS — Spotify, browsers, mpv), a calendar, a pomodoro timer, a to-do list, quick notes, and a built-in **AI chat**. The player's progress line is the Android 14 squiggle — it travels while playing and relaxes flat when you pause.

**The AI assistant.** A full chat client living in the dashboard, backed by a pure-Python (stdlib-only, no pip) agent. Talk to a **local** model through Ollama, or bring your own **OpenAI / Anthropic** key — mix as many providers and models as you like and switch between them from a dropdown. What it can do:

- **Runs tools** — read files, list directories, run shell commands, write files — so it can actually *do* things on your box, not just chat. You pick the trust level: **Manual** pops a Run/Deny card before anything touches your system, **Auto** lets it run unprompted.
- **Web search**, provider-agnostic — Tavily, Serper, SerpAPI, Firecrawl, or Brave; pick one and drop in its key.
- **Memory across chats** — it can remember facts about you and pull them into later conversations (optionally embedding-ranked).
- **Reasoning** — a Think toggle surfaces the model's thought process in a collapsible pane (on models that support it).
- **Screenshot region** — grab part of the screen and ask about what's on it.

**Your keys stay yours.** API keys are encrypted at rest in a passphrase-locked vault (AES-256 via GPG) — `settings.json` never holds a key. And nothing leaves your machine at all unless you point it at a cloud provider; run everything against local Ollama and it's fully offline.

**Settings** (`SUPER + W`). Recolour the entire bar — every accent, font, and font size — and watch it update as you type. Switch layouts, arrange modules, set idle and lock-screen behaviour, and pick your default browser/terminal/file-manager from whatever you actually have installed.

**Lock & idle, done right.** A hyprlock screen with the time, date, who's logged in, and battery — deliberately not a system-monitor dashboard, since everything else is a keystroke away once you're back in. hypridle timeouts are set from the Settings panel (lock → screen off → suspend), and you pick the lock wallpaper and its blur from the same place.

**It heals itself after suspend.** hyprlock has a habit of dying on resume on NVIDIA, which classically leaves Hyprland locked with *no* lock client — the "lockdead" screen, unrecoverable without a reboot. A resume hook wakes the display and respawns the locker if it finds the session still locked, so a crash costs you a second instead of your session.

**Native launchers.** App launcher, power menu, and a keybinding cheat-sheet — all part of the shell, no rofi in sight. The cheat-sheet is generated from `hyprctl binds` at runtime rather than parsed out of a config file, so it can never drift from the keys you actually have bound.

**Wallpapers.** A picker with a carousel. A set ships in the repo and lands in `~/Pictures/wallpapers` on install — drop your own images in the same folder and they show up too.

**Configured in Lua, not hyprlang.** Hyprland moved its config language to Lua in 0.55 and drops hyprlang after 0.57, so the whole config is already `hyprland.lua` / `keybindings.lua` / `windowrules.lua`. That buys real functions and loops instead of copy-pasted lines — the ten workspace binds are a `for` loop — and every bind carries a description, which is what the cheat-sheet reads back out.

**Multi-GPU laptops get a session that picks the right GPU.** On a machine with more than one GPU the installer adds a *"Hyprland (GPU-ordered)"* session that pins whichever card is actually driving a connected display as the compositor's primary. Every card stays available — dropping one would silently kill whatever outputs are wired to it, which on most laptops means HDMI. The order is worked out at login, so docking and undocking stay correct. The stock session is left untouched next to it as a fallback.

## Specifications

The full stack the installer stands up, so you know exactly what you're getting:

| Layer | What it uses |
|---|---|
| **Base** | Arch Linux · Wayland |
| **Compositor** | [Hyprland](https://hyprland.org) (+ XWayland) — configured in **Lua** (0.55+), not hyprlang |
| **Shell / bar** | [Quickshell](https://quickshell.outfoxxed.me) — the bar, Control Center, dashboard, settings, launchers, wallpaper picker (all QML) |
| **Lock / idle** | hyprlock · hypridle |
| **Login manager** | SDDM (Wayland greeter) |
| **Audio** | PipeWire · WirePlumber · pavucontrol |
| **Network / Bluetooth** | NetworkManager · BlueZ · blueman |
| **Power** | power-profiles-daemon |
| **Notifications** | served by the Quickshell bar itself — no separate daemon |
| **Wallpaper daemon** | awww (the swww fork this config drives) |
| **Screenshots / picker** | grim · slurp · satty · hyprshot · hyprpicker |
| **Clipboard** | wl-clipboard · cliphist |
| **Terminal** (default) | kitty |
| **Login shell** | zsh + the Headline prompt theme |
| **Fonts** | Inter (UI) · JetBrainsMono Nerd (mono + icons) · Symbols Nerd · Noto · Font Awesome |
| **AI assistant** | Python-stdlib backend (no pip) — Ollama local, or OpenAI / Anthropic keys, keys encrypted at rest (AES-256) |
| **GPU drivers** | auto-selected per machine — NVIDIA (open) / AMD / Intel, hybrid-aware, with matching microcode |
| **App theming** | adw-gtk3 + Papirus, recoloured per theme into gtk-3.0 / gtk-4.0 / qt6ct |
| **Themes** | 14 palettes + a per-slot palette editor, exported to the shell, hyprlock, Hyprland borders, kitty, GTK and Qt |

**Requirements:** a fresh **Arch Linux** install, a normal (non-root) user with `sudo`, and a network connection. An AUR helper (paru/yay) is installed for you if you don't have one. Budget ~2–4 GB for packages and about ten minutes.

## Getting started

You'll need a **fresh Arch install** with a normal user (not root). One line:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/0znio/oznos/main/bootstrap.sh)
```

That script checks what distro you're on, pulls this repo (or [oznos-nix](https://github.com/0znio/oznos-nix) if you're on NixOS), and hands off to the installer. Prefer to do it by hand?

```bash
git clone https://github.com/0znio/oznos.git ~/.config/oznos
cd ~/.config/oznos
./install.sh
```

Not sure? Look before you leap:

```bash
./install.sh --dry-run   # prints every step, changes nothing
./install.sh --yes       # skip the confirmations if you trust it
```

Reboot when it's done, log in through SDDM, and you're on the desktop.

> **On NixOS?** There's a sibling repo — **[oznos-nix](https://github.com/0znio/oznos-nix)** — that
> ships the same desktop as a flake (a NixOS module + Home-Manager). The one-liner above sends you
> there automatically if it detects NixOS.

### What the installer actually does

It's interactive and it explains itself as it goes, but in short:

1. **Checks** you're on Arch, not root, with sudo and a network.
2. **Detects your hardware** — GPU (NVIDIA / AMD / Intel, including hybrid laptops), CPU vendor, whether multilib is on, which AUR helper you have, which login manager. It installs the right drivers and microcode for *your* box, not a generic set.
3. **Fixes the NVIDIA black screen — automatically.** If it detects an NVIDIA GPU, it applies the classic early-KMS fix for you: adds the `nvidia` modules to `mkinitcpio.conf`, writes `modeset=1` to `/etc/modprobe.d/nvidia.conf`, and rebuilds the initramfs so the driver is up before SDDM draws. The only prompt is a single yes/no before it edits `mkinitcpio.conf` (default yes; `--yes` skips even that). Not on NVIDIA? The whole step is skipped and the `require("nvidia")` line is commented out of your Hyprland config.

   It also checks the card's **generation**: `nvidia-open` only supports Turing and newer, and on anything older it installs fine and then silently fails to load — a black screen you'd only meet after rebooting. Older cards are offered the proprietary `nvidia` driver instead.

   And it's **hybrid-aware**. The usual "NVIDIA on Wayland" environment variables assume NVIDIA is your *only* GPU; on a laptop with an iGPU a global `LIBVA_DRIVER_NAME=nvidia` forces the wrong VA-API driver onto everything rendering on the integrated chip. So those variables are only written on dedicated-GPU machines. On a hybrid box you get `prime-run` instead, which puts a single app on the dGPU without dragging the whole session there.

4. **Sets up a GPU-ordered session on multi-GPU machines** — see above. Vendor-agnostic: AMD+NVIDIA, Intel+NVIDIA, or two cards from the same vendor all work the same way.
5. **Installs the packages**, figuring out repo-vs-AUR for each one at runtime so it doesn't matter how your mirror splits things. Anything it can't find is reported and skipped — the run never dies on one bad package.
6. **Asks what you want** — browser, terminal, file manager, editor, plus optional extras like VS Code, Discord, Spotify, OBS, Steam — installs them, and wires them into the keybindings.
7. **Deploys the configs**, backing up anything already in `~/.config` to a timestamped folder first.
8. **Exports the theme** to hyprlock, Hyprland's border colours, kitty, GTK 3/4 and Qt, so application windows match the shell from first login instead of falling back to default grey.
9. **Turns on services** (NetworkManager, Bluetooth, power-profiles-daemon).
10. **Sets up zsh** — installs it if missing, drops in a cleaned `.zshrc` and the Headline prompt theme (your old `.zshrc` is backed up), and offers to switch your login shell over from whatever you're on now.

## Keybindings

The essentials — the rest live in the cheat-sheet (`SUPER + H`):

| Shortcut | Does |
|---|---|
| `SUPER + Return` | Terminal |
| `SUPER + B` / `SUPER + F` | Browser / file manager |
| `SUPER + A` | App launcher |
| `SUPER + Space` | Control Center |
| `SUPER + N` | Dashboard sidebar |
| `SUPER + W` | Settings |
| `SUPER + L` | Lock the screen |
| `SUPER + Shift + W` | Wallpaper picker |
| `SUPER + Backspace` | Power menu |
| `SUPER + H` | Keybinding cheat-sheet |

## A few honest caveats

- **It's Arch-only.** The installer leans on pacman and an AUR helper. No apologies — that's the target.
- **It sets up a base, not a fork of your life.** rofi, Waybar, and file-manager configs are deliberately left out — they're either replaced by the Quickshell pieces or a personal choice the installer asks about. Your notes, tasks, and pomodoro state aren't shipped; they start fresh.
- **Read the dry-run** if you're nervous. It touches your bootloader config (NVIDIA only) and your `~/.config`. It backs things up, but you should know what's happening.
- **It needs Hyprland 0.55 or newer.** The config is Lua; hyprlang was dropped upstream after 0.57, so there's no going back to `.conf` here. If you're pinned to an older Hyprland, this isn't for you yet.
- **The shell owns notifications, so don't run a second daemon.** Only one process can hold `org.freedesktop.Notifications`. The installer doesn't install dunst or swaync; if you already have one running it will win the race and you'll get its popups instead of the themed ones.
- **GTK/Qt theming recolours `adw-gtk3`, it doesn't replace your theme engine.** `theme-export.py` writes `gtk.css`, `settings.ini` and `qt6ct.conf`. If you hand-maintain those files, it will overwrite them — every generated file says so in its first line.
- **`hyprctl dispatch` syntax changed with Lua.** If you script against Hyprland yourself, `hyprctl dispatch workspace 3` is now `hyprctl dispatch 'hl.dsp.focus({workspace = 3})'`, and `hyprctl keyword` is gone in favour of `hyprctl eval`. Worth knowing before you wonder why an old script went quiet.

## Under the hood

```
~/.config/oznos/
├── bootstrap.sh        # the curl one-liner entry point (picks Arch vs NixOS)
├── install.sh          # the installer
├── dependencies.txt    # the package manifest it reads
├── lib/                # hardware detection + prompts
├── Makefile            # `make check` — see below
├── scripts/            # repo tooling (theme catalogue validator)
├── wallpapers/         # the bundled wallpaper set → ~/Pictures/wallpapers
└── dotfiles/           # what lands in ~/.config
    ├── hypr/           #   Hyprland (*.lua), hyprlock, hypridle, scripts
    │                   #   scripts/theme-export.py pushes themes to GTK/Qt/kitty
    ├── quickshell/     #   the bar, dashboard, settings, wallpaper picker
    ├── kitty/          #   terminal
    └── zsh/            #   cleaned .zshrc + the Headline prompt theme
```

The bar and everything around it is QML under `dotfiles/quickshell/bar/`. If you want to poke at it, it hot-reloads on save — which is convenient right up until a typo replaces your bar with an error toast, so:

```bash
make check
```

validates the Hyprland config actually parses (`Hyprland --verify-config`), that every QML file loads (`qs -p`), that the shell scripts and Python compile, and that every theme in `themes.json` has all seventeen slots and enough text/background contrast to be readable. It's read-only — safe to run against a live session — and it's what CI runs on every push.

**Adding a theme** is one object in `dotfiles/quickshell/bar/themes.json`. Give it the seventeen slots and it appears in the picker, exports to GTK/Qt/kitty/hyprlock, and recolours every module — the module colours are *derived* from the palette, not listed per theme.

## Support the project

I build this in my spare time and give it away. If it saved you an afternoon of fighting with dotfiles, or you just like where it's going, a coffee genuinely makes my day:

<div align="center">

[![Buy me a coffee on Ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/oznio)

**Ko-fi:** [ko-fi.com/oznio](https://ko-fi.com/oznio) · **YouTube:** `<add your channel link here>`

</div>

Bug reports and ideas are just as welcome as coffee — open an issue.

---

<div align="center">
<sub>Built with Hyprland, Quickshell, and far too many late nights.</sub>
</div>
