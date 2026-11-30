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

# ... (content continues with the fix applied)
# Ensure ~/.config exists and is owned by the target user before
# xdg-user-dirs-update tries to write ~/.config/user-dirs.dirs
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$TARGET_HOME/.config"

runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" LANG="${LANG:-C}" \
    xdg-user-dirs-update
# ... rest of script
