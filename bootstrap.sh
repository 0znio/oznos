#!/usr/bin/env bash
#
# OznOS bootstrap — the one-liner entry point.
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/0znio/oznos/main/bootstrap.sh)
#
# It figures out whether you're on Arch or NixOS, grabs the matching repo
# (oznos for Arch, oznos-nix for NixOS), and hands off to that repo's
# installer. Anything after `--` is forwarded to the installer, e.g.:
#
#   bash <(curl -fsSL .../bootstrap.sh) -- --dry-run
#
set -euo pipefail

# ── EDIT ME: your GitHub username / org that hosts oznos and oznos-nix ───────
GH_USER="0znio"

ARCH_REPO="https://github.com/$GH_USER/oznos.git"
NIX_REPO="https://github.com/$GH_USER/oznos-nix.git"

c()   { printf '\e[%sm' "$1"; }
say()  { printf '  %s%s%s\n' "$(c '38;5;177')" "$*" "$(c 0)"; }
warn() { printf '  %s! %s%s\n' "$(c '38;5;221')" "$*" "$(c 0)"; }
die()  { printf '  %s✗ %s%s\n' "$(c '38;5;203')" "$*" "$(c 0)" >&2; exit 1; }

# Everything is forwarded to the installer. A lone `--` separator is accepted
# and dropped, so both of these do the same thing:
#     bash <(curl …/bootstrap.sh) --dry-run
#     bash <(curl …/bootstrap.sh) -- --dry-run
FWD=()
for a in "$@"; do
    [ "$a" = "--" ] && continue
    FWD+=("$a")
done

# ── detect distro ────────────────────────────────────────────────────────────
DISTRO=""
if [ -e /etc/NIXOS ] || grep -qiE '^ID="?nixos' /etc/os-release 2>/dev/null; then
    DISTRO=nixos; REPO="$NIX_REPO"; DEST="$HOME/.config/oznos-nix"
elif [ -e /etc/arch-release ] || grep -qiE '^ID="?(arch|cachyos|endeavouros|manjaro|garuda)' /etc/os-release 2>/dev/null; then
    DISTRO=arch;  REPO="$ARCH_REPO"; DEST="$HOME/.config/oznos"
else
    die "unsupported distro — OznOS targets Arch (pacman) and NixOS. Detected: $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}")"
fi

[ "$(id -u)" -ne 0 ] || die "run this as your normal user, not root."
say "OznOS bootstrap — detected ${DISTRO}."

# ── make sure we can clone ───────────────────────────────────────────────────
# Return a working `git` invocation. On a bare NixOS we borrow one via nix run
# rather than installing anything permanently.
GIT="git"
if ! command -v git >/dev/null 2>&1; then
    if [ "$DISTRO" = arch ]; then
        say "installing git…"
        sudo pacman -Sy --needed --noconfirm git
    elif [ "$DISTRO" = nixos ]; then
        GIT="nix --extra-experimental-features nix-command --extra-experimental-features flakes run nixpkgs#git --"
    fi
fi

# ── fetch / update the repo ──────────────────────────────────────────────────
if [ -d "$DEST/.git" ]; then
    say "updating existing checkout at $DEST"
    $GIT -C "$DEST" pull --ff-only || warn "couldn't fast-forward — using the checkout as-is"
else
    [ -e "$DEST" ] && die "$DEST exists but isn't a git checkout — move it aside and retry."
    say "cloning $REPO → $DEST"
    $GIT clone --depth 1 "$REPO" "$DEST"
fi

# ── hand off to the real installer ───────────────────────────────────────────
[ -f "$DEST/install.sh" ] || die "install.sh missing in $DEST — repo layout changed?"
chmod +x "$DEST/install.sh" 2>/dev/null || true
export OZNOS_GH_USER="$GH_USER"   # so the NixOS installer's snippet shows your user
say "handing off to the ${DISTRO} installer…"
echo
exec bash "$DEST/install.sh" ${FWD[@]+"${FWD[@]}"}
