#!/usr/bin/env bash
# common.sh — logging, prompts and small helpers shared across the installer.

# ── colours ──
if [ -t 1 ]; then
    C_RESET=$'\e[0m'; C_DIM=$'\e[2m'; C_BOLD=$'\e[1m'
    C_BLUE=$'\e[38;5;39m'; C_GREEN=$'\e[38;5;42m'; C_YELLOW=$'\e[38;5;221m'
    C_RED=$'\e[38;5;203m'; C_MAGENTA=$'\e[38;5;177m'
else
    C_RESET=; C_DIM=; C_BOLD=; C_BLUE=; C_GREEN=; C_YELLOW=; C_RED=; C_MAGENTA=
fi

step()  { printf '\n%s▎ %s%s\n' "$C_BLUE$C_BOLD" "$*" "$C_RESET"; }
info()  { printf '  %s•%s %s\n' "$C_DIM" "$C_RESET" "$*"; }
ok()    { printf '  %s✔%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn()  { printf '  %s!%s %s\n' "$C_YELLOW" "$C_RESET" "$*"; }
err()   { printf '  %s✗%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }
die()   { err "$*"; exit 1; }

# banner
banner() {
    printf '%s' "$C_MAGENTA$C_BOLD"
    cat <<'EOF'
   ▄▄▄   ▒███████▒ ███▄    █  ▒█████    ██████
  ▒████▄ ▒ ▒ ▒ ▄▀░ ██ ▀█   █ ▒██▒  ██▒▒██    ▒
  ▒██  ▀█▄░ ▒ ▄▀▒░▓██  ▀█ ██▒▒██░  ██▒░ ▓██▄
  ░██▄▄▄▄██ ▄▀▒   ▓██▒  ▐▌██▒▒██   ██░  ▒   ██▒
   ▓█   ▓██▒███████▒▒██░   ▓██░░ ████▓▒░▒██████▒▒
EOF
    printf '%s' "$C_RESET"
    printf '  %sa reproducible Hyprland + Quickshell desktop%s\n' "$C_DIM" "$C_RESET"
}

# ask_yn <prompt> <default:y|n>  → returns 0 for yes
ask_yn() {
    local prompt="$1" def="${2:-y}" ans hint
    [ "$def" = y ] && hint="[Y/n]" || hint="[y/N]"
    if [ "${OZNOS_ASSUME_YES:-0}" = 1 ]; then return 0; fi
    read -r -p "  ${C_BOLD}?${C_RESET} ${prompt} ${C_DIM}${hint}${C_RESET} " ans
    ans="${ans:-$def}"
    [[ "$ans" =~ ^[Yy] ]]
}

# choose <prompt> <options...>  → echoes the chosen option to stdout
choose() {
    local prompt="$1"; shift
    local opts=("$@") i

    # Non-interactive: --yes, or stdin is not a terminal (piped, </dev/null, CI).
    # Without this the read loop below can never succeed and spins forever —
    # `./install.sh --dry-run --yes` used to hang here burning a core.
    if [ "${OZNOS_ASSUME_YES:-0}" = 1 ] || [ ! -t 0 ]; then
        printf '  %s?%s %s %s→ %s%s\n' "$C_BOLD" "$C_RESET" "$prompt" \
               "$C_DIM" "${opts[0]}" "$C_RESET" >&2
        printf '%s' "${opts[0]}"
        return 0
    fi

    printf '  %s?%s %s\n' "$C_BOLD" "$C_RESET" "$prompt" >&2
    for i in "${!opts[@]}"; do
        printf '      %s%2d%s) %s\n' "$C_BLUE" "$((i+1))" "$C_RESET" "${opts[$i]}" >&2
    done
    local sel
    while true; do
        # A failed read means EOF (stdin closed mid-run) — fall back to the
        # first option instead of looping on a stream that will never yield.
        if ! read -r -p "      choice [1-${#opts[@]}]: " sel; then
            printf '%s' "${opts[0]}"; return 0
        fi
        [[ "$sel" =~ ^[0-9]+$ ]] && (( sel>=1 && sel<=${#opts[@]} )) && break
    done
    printf '%s' "${opts[$((sel-1))]}"
}

# multi-choose: space-separated indices → echoes chosen options (newline sep)
choose_many() {
    local prompt="$1"; shift
    local opts=("$@") i
    printf '  %s?%s %s %s(space-separated, blank = none)%s\n' "$C_BOLD" "$C_RESET" "$prompt" "$C_DIM" "$C_RESET" >&2
    for i in "${!opts[@]}"; do
        printf '      %s%2d%s) %s\n' "$C_BLUE" "$((i+1))" "$C_RESET" "${opts[$i]}" >&2
    done
    local line tok
    read -r -p "      choices: " line
    for tok in $line; do
        [[ "$tok" =~ ^[0-9]+$ ]] && (( tok>=1 && tok<=${#opts[@]} )) && printf '%s\n' "${opts[$((tok-1))]}"
    done
}

have() { command -v "$1" >/dev/null 2>&1; }
