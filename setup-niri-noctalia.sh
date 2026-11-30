#!/usr/bin/env bash
#
# Niri + Noctalia desktop setup for Arch Linux
# Official repositories only (core/extra) -- no AUR.
#
# Intended for a brand-new Arch installation.
#
# Usage:
#   sudo bash setup-niri-noctalia.sh
#
# What it does:
#   1. Full system upgrade (with warning)
#   2. Install niri, noctalia, ly, xdg-user-dirs and a minimal Wayland stack
#      (no fuzzel -- Mod+D opens Noctalia's launcher/search)
#   3. Verify binaries
#   4. Prepare user config directories
#   5. Create the standard XDG user folders (~/Documents, ~/Downloads, ...)
#   6. Write ~/.config/niri/config.kdl (based on niri's shipped default)
#   7. Validate that config with `niri validate`
#   8. Enable ly on a free TTY and disable that TTY's getty
#   9. Print verification / next steps
#
set -euo pipefail

export LC_ALL=C

step() { printf '\n\033[1;34m==> STEP %s: %s\033[0m\n' "$1" "$2"; }
ok()   { printf '    \033[1;32m[OK]\033[0m %s\n' "$*"; }
warn() { printf '    \033[1;33m[WARN]\033[0m %s\n' "$*"; }
fail() { printf '    \033[1;31m[FAIL]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 0. Preflight
# ---------------------------------------------------------------------------
step 0 "Preflight"
[[ "$EUID" -eq 0 ]] || fail "This script must be run with sudo: sudo bash $0"

TARGET_USER="${SUDO_USER:-}"
if [[ -z "$TARGET_USER" || "$TARGET_USER" == "root" ]]; then
    TARGET_USER="$(awk -F: '$3 >= 1000 && $3 < 65534 { print $1; exit }' /etc/passwd)"
    warn "No reliable SUDO_USER; fell back to '$TARGET_USER'. Verify this is correct."
fi
[[ -n "$TARGET_USER" ]] || fail "Could not determine target user"
getent passwd "$TARGET_USER" >/dev/null || fail "User '$TARGET_USER' not found"

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
TARGET_GROUP="$(id -gn "$TARGET_USER")"
[[ -d "$TARGET_HOME" ]] || fail "Home directory '$TARGET_HOME' does not exist"

# Only the official Arch repos are used -- nothing is added here.
grep -q '^\[extra\]' /etc/pacman.conf || warn "[extra] repo not found in /etc/pacman.conf"

ok "Target user     : $TARGET_USER"
ok "Target home     : $TARGET_HOME"
ok "Repos used      : core / extra only (no AUR)"
ok "Current kernel  : $(uname -r)"
