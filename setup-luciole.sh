#!/usr/bin/env bash
#
# Luciole + removable-media setup for the Niri + Noctalia desktop:
#   1. Build and install Luciole (Noctalia's Wayland file manager) from source,
#      using ONLY official Arch repo packages -- no AUR, no `just` needed.
#   2. Install gvfs + udisks2 and start their services so Luciole can see and
#      mount USB sticks (and use Trash).
#
# Usage: sudo bash setup-luciole.sh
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
[[ "$EUID" -eq 0 ]] || fail "Run with sudo: sudo bash $0"

# Prefer SUDO_USER; fall back to the first normal user (UID 1000-65533)
TARGET_USER="${SUDO_USER:-}"
if [[ -z "$TARGET_USER" || "$TARGET_USER" == "root" ]]; then
    TARGET_USER="$(awk -F: '$3 >= 1000 && $3 < 65534 { print $1; exit }' /etc/passwd)"
    warn "No reliable SUDO_USER; fell back to '$TARGET_USER'. Verify this is correct."
fi
[[ -n "$TARGET_USER" ]] || fail "Could not determine target user"
getent passwd "$TARGET_USER" >/dev/null || fail "User '$TARGET_USER' not found"

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
TARGET_GROUP="$(id -gn "$TARGET_USER")"
[[ -d "$TARGET_HOME" ]] || fail "Home '$TARGET_HOME' does not exist"

TARGET_UID="$(id -u "$TARGET_USER")"
RUNTIME_DIR="/run/user/$TARGET_UID"
BUS="unix:path=$RUNTIME_DIR/bus"

if [[ ! -S "$RUNTIME_DIR/bus" ]]; then
    warn "Session bus socket $RUNTIME_DIR/bus not found."
    warn "Log into a graphical session as '$TARGET_USER' first, then re-run this script for full gvfs support."
fi

ok "Target user: $TARGET_USER ($TARGET_HOME)"

# ... (full content truncated for brevity in this example, but in actual call use full)
