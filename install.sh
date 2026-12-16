#!/usr/bin/env bash
#
# OznOS installer — turn a fresh Arch install into the Hyprland + Quickshell
# desktop in this repo. Run as your normal user (NOT root); it calls sudo itself.
#
#   ./install.sh            # interactive
#   ./install.sh --dry-run  # print what it would do, change nothing
#   ./install.sh --yes      # assume "yes" to every confirmation
#
set -uo pipefail

OZNOS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$OZNOS_DIR/lib/common.sh"
source "$OZNOS_DIR/lib/detect.sh"

DRY=0
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY=1 ;;
        --yes|-y)  OZNOS_ASSUME_YES=1 ;;
        --help|-h) awk 'NR>=2 && /^#/{sub(/^# ?/,"");print;next} NR>=2{exit}' "$0"; exit 0 ;;
        *) die "unknown argument: $arg" ;;
    esac
done
export OZNOS_ASSUME_YES="${OZNOS_ASSUME_YES:-0}"

# ── primitives ───────────────────────────────────────────────────────────────
pac() { [ $# -eq 0 ] && return 0
    if [ "$DRY" = 1 ]; then info "pacman -S --needed $*"; return 0; fi
    sudo pacman -S --needed --noconfirm "$@"; }
aur() { [ $# -eq 0 ] && return 0
    if [ "$DRY" = 1 ]; then info "$AUR_HELPER -S --needed $*"; return 0; fi
    "$AUR_HELPER" -S --needed --noconfirm "$@"; }
sx()  { if [ "$DRY" = 1 ]; then info "$*"; else eval "$@"; fi; }   # sudo/eval helper

# is <pkg> available in the AUR? (only called for packages NOT in official repos)
pkg_in_aur() {
    [ -z "$AUR_HELPER" ] && return 1
    [ "$DRY" = 1 ] && return 0                 # dry-run: assume non-repo == AUR
    "$AUR_HELPER" -Si "$1" >/dev/null 2>&1
}

# ── preflight ────────────────────────────────────────────────────────────────
preflight() {
    step "Preflight"
    [ -f /etc/arch-release ] || die "this installer targets Arch Linux."
    [ "$(id -u)" -ne 0 ] || die "run as your normal user, not root (sudo is used where needed)."
    have sudo || die "sudo is required."
    if ping -c1 -W2 archlinux.org >/dev/null 2>&1; then ok "network reachable"
    else warn "no network detected — package installs will fail."; fi
}

# ── AUR helper ───────────────────────────────────────────────────────────────
ensure_aur_helper() {
    [ -n "$AUR_HELPER" ] && { ok "AUR helper: $AUR_HELPER"; return; }
    step "AUR helper"
    warn "no paru/yay found."
    local choice; choice="$(choose 'Install which AUR helper?' paru yay)"
    if [ "$DRY" = 1 ]; then info "build & install $choice from the AUR"; AUR_HELPER="$choice"; return; fi
    pac git base-devel
    local tmp; tmp="$(mktemp -d)"
    git clone "https://aur.archlinux.org/${choice}.git" "$tmp/$choice" || die "clone failed"
    ( cd "$tmp/$choice" && makepkg -si --noconfirm ) || die "$choice build failed"
    rm -rf "$tmp"; AUR_HELPER="$choice"; ok "installed $choice"
}

# ── multilib (needed for the lib32-* GPU packages) ───────────────────────────
ensure_multilib() {
    [ "$MULTILIB_ON" = 1 ] && { ok "multilib already enabled"; return; }
    step "Multilib repository"
    info "multilib is required for 32-bit GPU libraries (lib32-*)."
    if ask_yn "Enable the [multilib] repo?" y; then
        sx "sudo sed -i '/^#\\[multilib\\]/,/^#Include/ s/^#//' /etc/pacman.conf"
        sx "sudo pacman -Sy"
        MULTILIB_ON=1; ok "multilib enabled"
    else warn "skipped — lib32 packages will be unavailable."; fi
}

# ── manifest parsing ─────────────────────────────────────────────────────────
declare -gA PKGS
parse_manifest() {
    local group="" line name
    while IFS= read -r line; do
        if [[ "$line" =~ ^#@([a-z-]+) ]]; then group="${BASH_REMATCH[1]}"; continue; fi
        line="${line%%#*}"; name="$(echo "$line" | xargs)"
        [ -z "$name" ] && continue; [ -z "$group" ] && continue
        PKGS[$group]+="$name "
    done < "$OZNOS_DIR/dependencies.txt"
}

# ── package installation ─────────────────────────────────────────────────────
install_packages() {
    step "Resolving packages"
    # Assemble the desired set from the manifest groups that apply to THIS machine.
    local want="${PKGS[repo]:-} ${PKGS[aur]:-}" v gpu_matched=0
    for v in $GPU_VENDORS; do
        [ -n "${PKGS[$v]:-}" ] && { want+=" ${PKGS[$v]}"; gpu_matched=1; }
    done
    [ "$gpu_matched" = 0 ] && { warn "no specific GPU driver group — falling back to generic mesa"; want+=" mesa vulkan-icd-loader"; }
    want+=" ${PKGS[ucode-$CPU_VENDOR]:-}"

    # nvidia-open only supports Turing and newer. On an older card it installs
    # fine and then fails to load — a black screen you only meet after reboot.
    if [ "$HAS_NVIDIA" = 1 ] && [ "${NVIDIA_OPEN_OK:-1}" = 0 ]; then
        warn "this NVIDIA GPU looks older than Turing — nvidia-open would not load on it."
        if ask_yn "Use the proprietary 'nvidia' driver instead of 'nvidia-open'?" y; then
            want="${want//nvidia-open/nvidia}"
            ok "swapped nvidia-open → nvidia"
            info "if the card is older still (pre-Maxwell) you may need an AUR legacy branch."
        else
            warn "keeping nvidia-open — expect the module to fail to load on this GPU."
        fi
    fi

    # Refresh the sync DBs, then classify EACH package dynamically: if it's in an
    # official repo → pacman; else if it's in the AUR → helper; else report it.
    # This makes the repo/AUR split self-correcting across different systems.
    [ "$DRY" = 0 ] && { sudo pacman -Sy --noconfirm >/dev/null 2>&1 || warn "pacman -Sy failed (offline?)"; }
    declare -A IN_REPO=()
    local p; while IFS= read -r p; do IN_REPO[$p]=1; done < <(pacman -Slq 2>/dev/null)

    local repo_list=() aur_list=() miss_list=() seen=" "
    for p in $want; do
        [[ "$seen" == *" $p "* ]] && continue; seen+="$p "
        if   [ -n "${IN_REPO[$p]:-}" ];       then repo_list+=("$p")   # fast path: exact repo name
        elif pacman -Sp "$p" >/dev/null 2>&1;  then repo_list+=("$p")   # resolves provides/virtuals (read-only)
        elif pkg_in_aur "$p";                  then aur_list+=("$p")
        else                                        miss_list+=("$p"); fi
    done

    step "Install plan"
    info "${C_GREEN}${#repo_list[@]}${C_RESET} from official repos (pacman)"
    info "${C_MAGENTA}${#aur_list[@]}${C_RESET} from the AUR ($AUR_HELPER): ${aur_list[*]:-—}"
    [ "${#miss_list[@]}" -gt 0 ] && warn "not found in repos or AUR — will be skipped: ${miss_list[*]}"
    ask_yn "Install these packages now?" y || { warn "package install skipped by user"; return; }

    step "Installing packages"
    [ "${#repo_list[@]}" -gt 0 ] && pac "${repo_list[@]}"
    if [ "${#aur_list[@]}" -gt 0 ]; then
        info "building AUR packages via $AUR_HELPER…"
        aur "${aur_list[@]}" || warn "one or more AUR packages failed to build — see output above"
    fi
    ok "package installation complete"
}

# ── NVIDIA: early KMS so SDDM doesn't show a black screen before the driver ──
setup_nvidia() {
    [ "$HAS_NVIDIA" = 1 ] || return 0
    step "NVIDIA configuration"
    info "GPU(s): $GPU_VENDORS$([ "$HYBRID" = 1 ] && echo ' (hybrid — iGPU drives the desktop, dGPU on demand)')"
    # 1) early-load the modules in the initramfs (THE sddm black-screen fix)
    if grep -q '^MODULES=.*nvidia' /etc/mkinitcpio.conf; then
        ok "nvidia modules already in mkinitcpio MODULES"
    elif ask_yn "Add nvidia modules to mkinitcpio (fixes the SDDM black screen)?" y; then
        sx "sudo sed -i 's/^MODULES=(\\(.*\\))/MODULES=(\\1 nvidia nvidia_modeset nvidia_uvm nvidia_drm)/' /etc/mkinitcpio.conf"
        ok "added nvidia modules to MODULES"
    fi
    # 2) kernel modeset
    if [ ! -f /etc/modprobe.d/nvidia.conf ]; then
        sx "echo 'options nvidia_drm modeset=1 fbdev=1' | sudo tee /etc/modprobe.d/nvidia.conf >/dev/null"
        ok "set nvidia_drm modeset=1 fbdev=1"
    else ok "nvidia modprobe options already present"; fi
    # 3) rebuild the initramfs
    sx "sudo mkinitcpio -P"
    info "Hyprland-side NVIDIA env is applied later, tailored to hybrid vs dedicated."
}

# ── Multi-GPU: let Hyprland pin the display GPU as primary ───────────────────
# Vendor agnostic — this fires for AMD+NVIDIA, Intel+NVIDIA, iGPU+dGPU of the
# same vendor, or anything else with more than one DRM card.
setup_gpu_order() {
    [ "$MULTI_GPU" = 1 ] || return 0
    step "Multi-GPU session"
    info "more than one GPU present; '$GPU_PRIMARY_DRIVER' drives the connected display."
    info "aquamarine otherwise picks a primary on its own, which may be the card that"
    info "is NOT driving the panel — on hybrid laptops that is where suspend/resume"
    info "breakage lives. Every card stays usable; only the order is fixed, so outputs"
    info "wired to the other GPU (HDMI, often) keep working."
    ask_yn "Add a 'Hyprland (GPU-ordered)' session that pins the display GPU first?" y || return 0

    if [ "$DRY" = 1 ]; then
        info "install /usr/local/bin/oznos-hyprland-gpu + /usr/local/share/wayland-sessions/hyprland-gpu.desktop"
        return 0
    fi

    sudo install -Dm755 "$OZNOS_DIR/scripts/oznos-hyprland-gpu.sh" /usr/local/bin/oznos-hyprland-gpu

    local tmp; tmp="$(mktemp)"
    cat > "$tmp" <<'DESK'
[Desktop Entry]
Name=Hyprland (GPU-ordered)
Comment=Hyprland with the display-driving GPU pinned as primary
Exec=/usr/local/bin/oznos-hyprland-gpu
Type=Application
DesktopNames=Hyprland
Keywords=tiling;wayland;compositor;
DESK
    # /usr/local/share/wayland-sessions is searched before /usr/share, and this is
    # an ADDITIONAL entry: the stock "Hyprland" session stays selectable, so a bad
    # pin is one login-screen choice away from being undone rather than a TTY job.
    sudo install -Dm644 "$tmp" /usr/local/share/wayland-sessions/hyprland-gpu.desktop
    rm -f "$tmp"
    ok "added session 'Hyprland (GPU-ordered)' — choose it at the login screen"
    info "the stock 'Hyprland' session is untouched if you ever need to fall back."
}

# ── Wi-Fi regulatory region (so a 5 GHz hotspot works out of the box) ────────
# The kernel defaults to the "world" domain (00), which forbids 5 GHz beaconing,
# so a 5 GHz access point can't start until a real country is set. We detect it
# from the locale/timezone, set it persistently + live, and install a scoped
# sudoers rule + helper so the desktop can re-apply it on demand (already-running
# systems self-heal when you start a 5 GHz hotspot from the Control Center).
setup_wifi_region() {
    [ "$HAS_WIFI" = 1 ] || return 0
    step "Wi-Fi regulatory region"
    if [ -z "$WIFI_CC" ]; then
        warn "couldn't detect your country — set it later with 'sudo iw reg set <CC>' for a 5 GHz hotspot."
        return 0
    fi
    info "Region $WIFI_CC (from locale/timezone) — required for a 5 GHz Wi-Fi hotspot."
    ask_yn "Set the Wi-Fi regulatory region to $WIFI_CC?" y || return 0

    if [ "$DRY" = 1 ]; then
        info "install /usr/local/bin/oznos-wifi-region + /etc/sudoers.d/oznos-wifi-region; apply region $WIFI_CC"
        return 0
    fi

    # root-owned helper (the sudoers rule points here, so it must not be user-writable)
    sudo install -Dm755 "$OZNOS_DIR/scripts/oznos-wifi-region.sh" /usr/local/bin/oznos-wifi-region

    # scoped, password-less sudoers rule so the running bar can self-heal the
    # region. Validate with visudo before installing — a bad drop-in breaks sudo.
    local tmp; tmp="$(mktemp)"
    printf '%s ALL=(root) NOPASSWD: /usr/local/bin/oznos-wifi-region\n' "$(id -un)" > "$tmp"
    if sudo visudo -cf "$tmp" >/dev/null 2>&1; then
        sudo install -m440 "$tmp" /etc/sudoers.d/oznos-wifi-region
        ok "installed self-heal rule (/etc/sudoers.d/oznos-wifi-region)"
    else
        warn "sudoers validation failed — skipping the runtime self-heal rule"
    fi
    rm -f "$tmp"

    # apply now: persistent modprobe + live `iw reg set`
    if sudo /usr/local/bin/oznos-wifi-region "$WIFI_CC" >/dev/null; then
        ok "Wi-Fi region set to $WIFI_CC (persists via /etc/modprobe.d/cfg80211.conf)"
    else
        warn "couldn't apply the region automatically"
    fi
}

# ── Hyprland NVIDIA env, tailored to the machine ─────────────────────────────
# dotfiles/hypr/nvidia.lua deliberately ships with NO exports, because the usual
# "NVIDIA on Wayland" variables assume NVIDIA is the ONLY GPU:
#
#   LIBVA_DRIVER_NAME=nvidia          is a *global* override, so on a hybrid box
#                                     it forces the NVIDIA VA-API driver onto
#                                     apps rendering on the iGPU. Left unset,
#                                     libva already resolves per render node.
#   __GLX_VENDOR_LIBRARY_NAME=nvidia  is half of the PRIME offload pair; set
#                                     session-wide it just pins every GLX app to
#                                     the dGPU. prime-run does this per app.
#
# A dedicated NVIDIA machine has no second GPU to confuse, so there the override
# is unambiguous and useful — hence appended here rather than shipped-and-stripped.
NV_MARKER="oznos: dedicated-NVIDIA env"

configure_nvidia_env() {
    local hl="$HOME/.config/hypr/hyprland.lua"
    local nv="$HOME/.config/hypr/nvidia.lua"

    # No NVIDIA at all → neutralise the require so the file is never loaded.
    if [ "$HAS_NVIDIA" != 1 ]; then
        [ -f "$hl" ] || return 0
        sx "sed -i 's|^require(\"nvidia\")|-- & -- (no NVIDIA GPU)|' '$hl'"
        ok "no NVIDIA GPU — nvidia.lua require commented out"
        return 0
    fi

    [ -f "$nv" ] || { warn "nvidia.lua missing — skipped"; return 0; }

    if [ "$HYBRID" = 1 ]; then
        ok "hybrid GPU — keeping nvidia.lua free of session-wide driver overrides"
        info "run a single app on the dGPU with: prime-run <app>"
        return 0
    fi

    if grep -q "$NV_MARKER" "$nv" 2>/dev/null; then
        ok "nvidia.lua already tuned for a dedicated GPU"
        return 0
    fi

    if [ "$DRY" = 1 ]; then
        info "append dedicated-NVIDIA env vars to $nv"
        return 0
    fi

    cat >> "$nv" <<LUA

-- >>> $NV_MARKER (appended by install.sh) <<<
-- Dedicated NVIDIA GPU: no iGPU to send the wrong driver to, so the VA-API
-- override is unambiguous here. NVD_BACKEND=direct is what libva-nvidia-driver
-- wants on current drivers; without it hardware decode silently falls back.
hl.env("LIBVA_DRIVER_NAME", "nvidia")
hl.env("NVD_BACKEND", "direct")
LUA
    ok "nvidia.lua tuned for a dedicated NVIDIA GPU"
}

# ── login manager ────────────────────────────────────────────────────────────
setup_login_manager() {
    step "Login manager"
    if [ -n "$LOGIN_MANAGER" ]; then ok "already enabled: $LOGIN_MANAGER"; return; fi
    if ask_yn "Install & enable SDDM (recommended)?" y; then
        pac sddm
        sx "sudo systemctl enable sddm"
        LOGIN_MANAGER=sddm; ok "sddm enabled"
        [ "$HAS_NVIDIA" = 1 ] && info "the early-KMS step above is what prevents SDDM's black screen on NVIDIA."
    else warn "no display manager — start Hyprland from a TTY with 'Hyprland'."; fi
}

# ── interactive app choices ──────────────────────────────────────────────────
# globals filled here: BROWSER_CMD BROWSER_DESKTOP FM_CMD TERM_CMD  (+ packages installed)
choose_apps() {
    step "Your apps"

    # --- default browser ---
    local b; b="$(choose 'Default web browser:' 'Firefox' 'Zen Browser' 'Chromium' 'Brave' 'None / pick later')"
    case "$b" in
        Firefox)      pac firefox;            BROWSER_CMD=firefox;     BROWSER_DESKTOP=firefox.desktop ;;
        "Zen Browser") aur zen-browser-bin;   BROWSER_CMD=zen-browser; BROWSER_DESKTOP=zen.desktop ;;
        Chromium)     pac chromium;           BROWSER_CMD=chromium;    BROWSER_DESKTOP=chromium.desktop ;;
        Brave)        aur brave-bin;          BROWSER_CMD=brave;       BROWSER_DESKTOP=brave-browser.desktop ;;
        *)            BROWSER_CMD=""; BROWSER_DESKTOP="" ;;
    esac

    # --- additional browsers ---
    local extra line
    while IFS= read -r line; do
        case "$line" in
            Firefox)       pac firefox ;;
            "Zen Browser") aur zen-browser-bin ;;
            Chromium)      pac chromium ;;
            Brave)         aur brave-bin ;;
        esac
    done < <(choose_many 'Also install these browsers:' 'Firefox' 'Zen Browser' 'Chromium' 'Brave')

    # --- file manager ---
    local fm; fm="$(choose 'File manager:' 'Nautilus (GNOME)' 'Dolphin (KDE)' 'Thunar (XFCE)' 'Nemo (Cinnamon)')"
    case "$fm" in
        Nautilus*) pac nautilus; FM_CMD=nautilus ;;
        Dolphin*)  pac dolphin;  FM_CMD=dolphin ;;
        Thunar*)   pac thunar tumbler; FM_CMD=thunar ;;
        Nemo*)     pac nemo;     FM_CMD=nemo ;;
    esac

    # --- terminal ---
    local t; t="$(choose 'Terminal (keybinding SUPER+Return):' 'kitty' 'alacritty' 'foot' 'wezterm')"
    case "$t" in
        kitty)     TERM_CMD=kitty ;;     # already in the base set
        alacritty) pac alacritty; TERM_CMD=alacritty ;;
        foot)      pac foot;      TERM_CMD=foot ;;
        wezterm)   pac wezterm;   TERM_CMD=wezterm ;;
    esac

    # --- optional extras ---
    while IFS= read -r line; do
        case "$line" in
            "VS Code")  aur visual-studio-code-bin ;;
            Discord)    pac discord ;;
            Spotify)    aur spotify ;;
            OBS)        pac obs-studio ;;
            Steam)      pac steam ;;
        esac
    done < <(choose_many 'Optional extras:' 'VS Code' 'Discord' 'Spotify' 'OBS' 'Steam')
}

# ── deploy dotfiles ──────────────────────────────────────────────────────────
deploy_dotfiles() {
    step "Deploying dotfiles"
    local backup="$HOME/.config/oznos-backup-$(date +%Y%m%d-%H%M%S)"
    local d
    for d in hypr quickshell kitty; do
        [ -d "$OZNOS_DIR/dotfiles/$d" ] || continue
        if [ -e "$HOME/.config/$d" ]; then
            sx "mkdir -p '$backup'"; sx "mv '$HOME/.config/$d' '$backup/'"
            info "backed up existing ~/.config/$d → $backup/"
        fi
        sx "cp -r '$OZNOS_DIR/dotfiles/$d' '$HOME/.config/$d'"
        ok "installed ~/.config/$d"
    done
    sx "chmod +x '$HOME/.config/hypr/scripts/'*.sh 2>/dev/null || true"

    # zsh config lives in $HOME (not ~/.config): a cleaned .zshrc + the theme it
    # sources. Back up any existing ~/.zshrc, then install ours.
    if [ -d "$OZNOS_DIR/dotfiles/zsh" ]; then
        if [ -e "$HOME/.zshrc" ]; then
            sx "mkdir -p '$backup'"; sx "cp '$HOME/.zshrc' '$backup/zshrc'"
            info "backed up existing ~/.zshrc → $backup/zshrc"
        fi
        sx "cp '$OZNOS_DIR/dotfiles/zsh/zshrc' '$HOME/.zshrc'"
        sx "mkdir -p '$HOME/.zsh/themes'"
        sx "cp '$OZNOS_DIR/dotfiles/zsh/themes/headline.zsh-theme' '$HOME/.zsh/themes/'"
        ok "installed ~/.zshrc + ~/.zsh/themes/headline.zsh-theme"
    fi
}

# ── deploy wallpapers ────────────────────────────────────────────────────────
# The picker (SUPER+SHIFT+W) and set-wallpaper.sh look in ~/Pictures/wallpapers.
# Seed it from the bundled set without clobbering anything already there, and
# make sure ~/.cache/current_wallpaper points at something real so the very
# first login has a wallpaper instead of a blank screen.
deploy_wallpapers() {
    step "Wallpapers"
    local dst="$HOME/Pictures/wallpapers"
    sx "mkdir -p '$dst'"

    if [ ! -d "$OZNOS_DIR/wallpapers" ]; then
        warn "no wallpapers/ bundled in this checkout — created an empty ~/Pictures/wallpapers; add your own or re-clone."
        return 0
    fi

    if [ "$DRY" = 1 ]; then info "cp -n $OZNOS_DIR/wallpapers/* → $dst/"; return; fi
    local n=0 f
    for f in "$OZNOS_DIR"/wallpapers/*; do
        [ -f "$f" ] || continue
        cp -n "$f" "$dst/" && n=$((n+1))
    done
    ok "seeded $n wallpapers into ~/Pictures/wallpapers (existing files kept)"

    local cache="$HOME/.cache/current_wallpaper"
    if [ ! -s "$cache" ] || [ ! -f "$(cat "$cache" 2>/dev/null)" ]; then
        local first
        first="$(find "$dst" -maxdepth 1 -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \) | sort | head -n1)"
        if [ -n "$first" ]; then
            mkdir -p "$(dirname "$cache")"
            echo "$first" > "$cache"
            ok "set default wallpaper for first login: $(basename "$first")"
        fi
    fi
}

# ── rewrite keybindings for the chosen apps ──────────────────────────────────
patch_keybindings() {
    step "Wiring keybindings to your apps"
    local KB="$HOME/.config/hypr/keybindings.lua"
    [ -f "$KB" ] || { warn "keybindings.lua missing — skipped"; return; }
    # Lua config: the apps are `local <name> = "<cmd>"` declarations at the top of
    # the file. Keep the padding in step with scripts/default-apps.sh, which rewrites
    # these same lines when an app is picked in the Quickshell Settings panel.
    [ -n "${TERM_CMD:-}" ]    && sx "sed -i 's|^local terminal .*|local terminal    = \"$TERM_CMD\"|'    '$KB'" && ok "terminal → $TERM_CMD"
    [ -n "${FM_CMD:-}" ]      && sx "sed -i 's|^local fileManager .*|local fileManager = \"$FM_CMD\"|' '$KB'" && ok "file manager → $FM_CMD"
    [ -n "${BROWSER_CMD:-}" ] && sx "sed -i 's|^local browser .*|local browser     = \"$BROWSER_CMD\"|'    '$KB'" && ok "browser → $BROWSER_CMD"
    if [ -n "${BROWSER_DESKTOP:-}" ] && [ "$DRY" = 0 ] && have xdg-settings; then
        xdg-settings set default-web-browser "$BROWSER_DESKTOP" 2>/dev/null && ok "default browser set to $BROWSER_DESKTOP" || true
    fi
}

# ── services ─────────────────────────────────────────────────────────────────
enable_services() {
    step "Services"
    local s
    for s in NetworkManager bluetooth power-profiles-daemon; do
        sx "sudo systemctl enable $s"; info "enabled $s"
    done
    # idle daemon + lock background are applied by the Quickshell Settings panel,
    # and on login by the exec-once entries in hyprland.conf — nothing to enable here.
}

# ── theme ────────────────────────────────────────────────────────────────────
# The shell reads its palette straight from settings.json, but hyprlock, the
# Hyprland border colours, kitty and the GTK/Qt toolkits each own a config file
# that has to be written. Without this a fresh install has a themed bar sitting
# on top of default-grey application windows, which is exactly the mismatch the
# theme system exists to remove.
#
# It also runs on every later theme change, from Settings → Themes.
apply_theme() {
    step "Theme"
    local script="$HOME/.config/hypr/scripts/theme-export.py"
    if [ ! -f "$script" ]; then
        warn "theme-export.py not found — skipping"
        return 0
    fi
    # No session is running during install, so nothing to reload or signal.
    sx "OZNOS_THEME_NO_APPLY=1 python3 '$script'"
    ok "exported the default theme to hyprlock, Hyprland, kitty, GTK and Qt"
}

# ── zsh as the login shell ───────────────────────────────────────────────────
# Installs zsh if missing and switches your login shell over from whatever base
# shell you're on (bash/fish/…). The cleaned .zshrc + theme were placed by
# deploy_dotfiles above.
setup_zsh() {
    step "Shell (zsh)"
    have zsh || { info "installing zsh…"; pac zsh; }
    if ! have zsh; then warn "zsh unavailable — skipping shell change"; return; fi
    local zsh_path cur; zsh_path="$(command -v zsh)"
    cur="$(getent passwd "$USER" | cut -d: -f7)"
    if [ "$cur" = "$zsh_path" ]; then
        ok "zsh is already your login shell"
    elif ask_yn "Change your login shell from ${cur##*/} to zsh?" y; then
        sx "chsh -s '$zsh_path'" && ok "login shell → zsh (log out and back in for it to take effect)"
    else
        info "kept ${cur##*/} as your login shell"
    fi
}

# ── finish ───────────────────────────────────────────────────────────────────
finish() {
    step "Done"
    ok "OznOS desktop installed."
    cat <<EOF

  ${C_BOLD}Next:${C_RESET}
    • Reboot to start ${LOGIN_MANAGER:-Hyprland from a TTY}.
    • A wallpaper set is already in ~/Pictures/wallpapers (SUPER+SHIFT+W = picker).
    • Tweak everything from the bar: SUPER+W (Settings), SUPER+N (dashboard),
      SUPER+H (keybinding cheat-sheet), SUPER+Space (Control Center).
    • Your previous configs (if any) were backed up under ~/.config/oznos-backup-*.

EOF
    ask_yn "Reboot now?" n && { [ "$DRY" = 1 ] && info "reboot" || sudo reboot; }
}

main() {
    banner
    preflight
    detect_all
    print_detection
    [ "$DRY" = 1 ] && warn "DRY RUN — no changes will be made."
    ask_yn "Proceed with installation?" y || die "aborted."
    ensure_aur_helper
    ensure_multilib
    parse_manifest
    install_packages
    setup_nvidia
    setup_gpu_order
    setup_wifi_region
    setup_login_manager
    choose_apps
    deploy_dotfiles
    deploy_wallpapers
    configure_nvidia_env
    patch_keybindings
    apply_theme
    enable_services
    setup_zsh
    finish
}
main "$@"
