#!/usr/bin/env bash
# detect.sh — hardware & system probing. Sets globals consumed by install.sh.

detect_all() {
    detect_gpu
    detect_gpu_cards
    detect_nvidia_generation
    detect_cpu
    detect_aur_helper
    detect_login_manager
    detect_multilib
    detect_wifi_region
}

# HAS_WIFI: is there a wireless interface? WIFI_CC: detected country (for the
# regulatory domain — 5 GHz hotspots need it). Detection lives in the shipped
# helper so the installer and the running desktop agree on one code path.
detect_wifi_region() {
    HAS_WIFI=0
    for d in /sys/class/net/*/wireless; do [ -e "$d" ] && HAS_WIFI=1 && break; done
    WIFI_CC=""
    [ "$HAS_WIFI" = 1 ] && WIFI_CC="$(bash "$OZNOS_DIR/scripts/oznos-wifi-region.sh" --detect 2>/dev/null)"
}

# GPU_VENDORS: space-separated set of {nvidia, amd, intel}
detect_gpu() {
    GPU_VENDORS=""
    local line
    while IFS= read -r line; do
        case "${line,,}" in
            *nvidia*)                 GPU_VENDORS+=" nvidia" ;;
            *"advanced micro"*|*amd*|*ati*) GPU_VENDORS+=" amd" ;;
            *intel*)                  GPU_VENDORS+=" intel" ;;
        esac
    done < <(lspci -nn 2>/dev/null | grep -Ei 'vga|3d|display')
    GPU_VENDORS="$(echo "$GPU_VENDORS" | tr ' ' '\n' | sort -u | grep -v '^$' | tr '\n' ' ' | sed 's/ *$//')"
    [ -z "$GPU_VENDORS" ] && GPU_VENDORS="unknown"
    HAS_NVIDIA=0; [[ " $GPU_VENDORS " == *" nvidia "* ]] && HAS_NVIDIA=1
    HYBRID=0; [[ "$HAS_NVIDIA" = 1 && ( " $GPU_VENDORS " == *" amd "* || " $GPU_VENDORS " == *" intel "* ) ]] && HYBRID=1
}

# NVIDIA_OPEN_OK: 1 when every NVIDIA GPU looks Turing-or-newer.
#
# The open kernel module (nvidia-open) only supports GSP-capable cards — Turing
# (RTX 20 / GTX 16) and later. Installing it on anything older leaves you with a
# driver that will not load, i.e. a black screen after reboot, which is a
# miserable thing to discover post-install.
#
# Heuristic: NVIDIA PCI device IDs below 0x1e00 predate Turing. It is coarse, so
# it only downgrades the *default* answer to a question rather than deciding
# silently. Class filter keeps us to display devices (0300 VGA, 0302 3D).
detect_nvidia_generation() {
    NVIDIA_OPEN_OK=1
    [ "${HAS_NVIDIA:-0}" = 1 ] || return 0
    local id
    while IFS= read -r id; do
        [ -n "$id" ] || continue
        [ $((16#$id)) -lt $((16#1e00)) ] && NVIDIA_OPEN_OK=0
    done < <( { lspci -n -d 10de::0300; lspci -n -d 10de::0302; } 2>/dev/null \
              | grep -oE '10de:[0-9a-f]{4}' | cut -d: -f2 )
}

# DRM-level GPU topology — vendor agnostic, so it covers AMD+NVIDIA, Intel+NVIDIA,
# AMD iGPU + AMD dGPU, Intel Arc, nouveau, VM virtio-gpu, etc. equally.
#
# GPU_CARDS          : ordered list of stable /dev/dri/by-path/*-card paths, with
#                      the GPU that actually drives a CONNECTED display first.
# GPU_PRIMARY_DRIVER : kernel driver of that first card (amdgpu, i915, nvidia, …)
# MULTI_GPU          : 1 when more than one card is present
#
# Ordering matters and exclusion is wrong: on this class of laptop the internal
# panel hangs off the iGPU while HDMI is wired to the dGPU, so dropping a card
# would silently kill an output. Every card stays available; only the *primary*
# is pinned.
detect_gpu_cards() {
    GPU_CARDS=""; GPU_PRIMARY_DRIVER=""; MULTI_GPU=0
    local card base pci path drv conn connected with_display="" without_display=""
    for card in /sys/class/drm/card[0-9]*; do
        base="$(basename "$card")"
        [[ "$base" == *-* ]] && continue          # skip connector entries (cardN-eDP-1)
        [ -e "$card/device" ] || continue
        pci="$(basename "$(readlink -f "$card/device")")"
        path="/dev/dri/by-path/pci-${pci}-card"   # by-path: cardN numbering is not boot-stable
        [ -e "$path" ] || continue
        drv="$(basename "$(readlink -f "$card/device/driver" 2>/dev/null)" 2>/dev/null)"

        connected=0
        for conn in "$card"-*; do
            [ -e "$conn/status" ] || continue
            [ "$(cat "$conn/status" 2>/dev/null)" = "connected" ] && { connected=1; break; }
        done

        if [ "$connected" = 1 ]; then
            with_display+="$path "
            [ -z "$GPU_PRIMARY_DRIVER" ] && GPU_PRIMARY_DRIVER="$drv"
        else
            without_display+="$path "
        fi
    done
    GPU_CARDS="$(echo "${with_display}${without_display}" | sed 's/  */ /g; s/ *$//')"
    [ "$(echo "$GPU_CARDS" | wc -w)" -gt 1 ] && MULTI_GPU=1
    [ -z "$GPU_PRIMARY_DRIVER" ] && GPU_PRIMARY_DRIVER="unknown"
}

# CPU_VENDOR: amd | intel | unknown
detect_cpu() {
    case "$(grep -m1 vendor_id /proc/cpuinfo | awk '{print $3}')" in
        AuthenticAMD) CPU_VENDOR=amd ;;
        GenuineIntel) CPU_VENDOR=intel ;;
        *)            CPU_VENDOR=unknown ;;
    esac
}

# AUR_HELPER: paru | yay | "" (none)
detect_aur_helper() {
    AUR_HELPER=""
    if   command -v paru >/dev/null 2>&1; then AUR_HELPER=paru
    elif command -v yay  >/dev/null 2>&1; then AUR_HELPER=yay
    fi
}

# LOGIN_MANAGER: the enabled DM (sddm/lightdm/gdm/ly/greetd) or "" if none
detect_login_manager() {
    LOGIN_MANAGER=""
    local dm
    for dm in sddm lightdm gdm ly greetd; do
        if systemctl is-enabled "$dm" >/dev/null 2>&1; then LOGIN_MANAGER="$dm"; break; fi
    done
}

# MULTILIB_ON: 1 if [multilib] is enabled in pacman.conf
detect_multilib() {
    if grep -q '^\[multilib\]' /etc/pacman.conf; then MULTILIB_ON=1; else MULTILIB_ON=0; fi
}

print_detection() {
    step "Detected system"
    info "GPU(s)        : ${GPU_VENDORS}$([ "$MULTI_GPU" = 1 ] && echo '  (multi-GPU)')"
    [ "$MULTI_GPU" = 1 ] && info "Display GPU   : ${GPU_PRIMARY_DRIVER}  (drives the connected output; pinned first)"
    info "CPU vendor    : ${CPU_VENDOR}"
    info "Multilib      : $([ "$MULTILIB_ON" = 1 ] && echo enabled || echo disabled)"
    info "AUR helper    : ${AUR_HELPER:-none found}"
    info "Login manager : ${LOGIN_MANAGER:-none enabled}"
    [ "$HAS_WIFI" = 1 ] && info "Wi-Fi region  : ${WIFI_CC:-undetected}$([ -n "$WIFI_CC" ] && echo '  (for 5 GHz hotspot)')"
}
