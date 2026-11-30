#!/usr/bin/env bash
#
# Ly + MangoWM + Noctalia desktop setup for Arch Linux
# Official repositories only (core/extra) -- no AUR.
#
# ... (full script with the same fix)
# Ensure ~/.config exists and is owned by the target user before
# xdg-user-dirs-update tries to write ~/.config/user-dirs.dirs
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$TARGET_HOME/.config"

runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" LANG="${LANG:-C}" \
    xdg-user-dirs-update
# ... rest of script
