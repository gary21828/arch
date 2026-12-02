#!/usr/bin/env bash
#
# Ly + Umbriel + Luciole + Noctalia desktop setup for Arch Linux
# Uses official repos + AUR (via yay) for Umbriel.
#
# Intended for a brand-new Arch installation.
#
# Usage:
#   sudo bash setup-umbriel-noctalia.sh
#
# What it does:
#   1. Full system upgrade (with warning)
#   2. Install base packages and yay (AUR helper) if missing
#   3. Install umbriel-git and luciole-git from the AUR
#   4. Prepare user config directories and XDG folders
#   5. Write ~/.config/umbriel/config.toml with the full Noctalia integration
#   6. Validate the installed session, binaries and config
#   7. Enable ly on a free TTY
#   8. Print verification / next steps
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

grep -q '^\[extra\]' /etc/pacman.conf || warn "[extra] repo not found in /etc/pacman.conf"

ok "Target user     : $TARGET_USER"
ok "Target home     : $TARGET_HOME"
ok "Repos used      : core / extra + AUR (via yay)"
ok "Current kernel  : $(uname -r)"

# ---------------------------------------------------------------------------
# 1. Full system upgrade
# ---------------------------------------------------------------------------
step 1 "Full system upgrade (pacman -Syu)"
warn "About to run a full system upgrade (pacman -Syu --noconfirm)."
warn "This is recommended for a brand-new install but can take a while and may require a reboot."
pacman -Syu --noconfirm
ok "System upgraded"

# ---------------------------------------------------------------------------
# 2. Install base packages + build tools for yay
# ---------------------------------------------------------------------------
step 2 "Install base packages and build tools"
PACKAGES=(
    base-devel
    git
    ly
    noctalia
    xdg-user-dirs
    alacritty
    xorg-xwayland
    xdg-desktop-portal
    xdg-desktop-portal-gtk
    wl-clipboard
    grim
    slurp
    brightnessctl
    sound-theme-freedesktop
    ttf-jetbrains-mono-nerd
    mesa
    polkit
    dbus
    gvfs
    udisks2
    dosfstools
    pipewire
    pipewire-pulse
    wireplumber
)
# Notes:
#   - xdg-desktop-portal-umbriel-git (screencast backend) is installed
#     automatically as a dependency of umbriel-git.
#   - pipewire/pulse/wireplumber provide the audio server that Noctalia's
#     volume keys control; noctalia only depends on the client libraries.
pacman -S --needed --noconfirm "${PACKAGES[@]}"
ok "Base packages installed"

# ---------------------------------------------------------------------------
# 3. Install yay (AUR helper) if missing
# ---------------------------------------------------------------------------
step 3 "Install yay (AUR helper)"
if command -v yay >/dev/null 2>&1; then
    ok "yay already installed: $(command -v yay)"
else
    YAY_SRC="$(mktemp -d /tmp/yay-bin.XXXXXX)"
    trap 'rm -rf "$YAY_SRC"' EXIT
    chown "$TARGET_USER:$TARGET_GROUP" "$YAY_SRC"
    runuser -u "$TARGET_USER" -- git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$YAY_SRC"
    runuser -u "$TARGET_USER" -- bash -c "cd '$YAY_SRC' && makepkg -si --noconfirm"
    ok "yay installed"
fi

# ---------------------------------------------------------------------------
# 4. Install Umbriel and Luciole from AUR
# ---------------------------------------------------------------------------
step 4 "Install umbriel-git and luciole-git from the AUR"
# umbriel-git is the maintained AUR package for the compositor; it pulls in
# xdg-desktop-portal-umbriel-git for screen sharing and screenshots.
# luciole-git is the file manager package.
runuser -u "$TARGET_USER" -- yay -S --needed --noconfirm umbriel-git luciole-git
ok "umbriel-git and luciole-git installed"

# setup-luciole.sh installs to /usr/local, which precedes /usr/bin in PATH.
# Warn instead of silently running an older, unmanaged Luciole build.
if [[ -x /usr/local/bin/luciole ]]; then
    warn "/usr/local/bin/luciole shadows the packaged /usr/bin/luciole"
    warn "Remove the /usr/local build to use luciole-git"
fi

# ---------------------------------------------------------------------------
# 5. Prepare user config directories and XDG folders
# ---------------------------------------------------------------------------
step 5 "Prepare directories and XDG user folders"
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" \
    "$TARGET_HOME/.config/umbriel" \
    "$TARGET_HOME/.config/noctalia" \
    "$TARGET_HOME/.local/state" \
    "$TARGET_HOME/Pictures/Screenshots"

# Ensure ~/.config exists with correct ownership
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$TARGET_HOME/.config"

runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" LANG="${LANG:-C}" \
    xdg-user-dirs-update

for d in Desktop Documents Downloads Music Pictures Public Templates Videos; do
    [[ -d "$TARGET_HOME/$d" ]] || fail "Folder ~/$d was not created"
    ok "~/$d"
done
ok "XDG folders and config directories ready"

# ---------------------------------------------------------------------------
# 6. Write Umbriel config with Noctalia integration
# ---------------------------------------------------------------------------
step 6 "Write ~/.config/umbriel/config.toml"
CFG="$TARGET_HOME/.config/umbriel/config.toml"

if [[ -f "$CFG" ]]; then
    cp -a "$CFG" "${CFG}.bak.$(date +%Y%m%d%H%M%S)"
    warn "Existing config backed up"
fi

# Minimal config based on the official Noctalia + Umbriel integration guide:
# https://docs.noctalia.dev/noctalia/compositor-settings/umbriel
cat > "$CFG" <<'EOF'
[general]
autostart = ["noctalia"]
mod_key = "Super"
xwayland = true

[layout]
gap = 10

# Rounded windows with a consistent border, plus a blurred background.
[appearance]
prefer_no_csd = true
border_width = 2
corner_radius = 10

[appearance.blur]
enabled = true
optimized = true
passes = 2
radius = 3
noise = 0.02
brightness = 0.9
contrast = 0.9
saturation = 1.1

[keybinds]
# Noctalia launcher, control centre and settings (IPC).
"Mod+Space" = "spawn noctalia msg panel-toggle launcher"
"Mod+D" = "spawn noctalia msg panel-toggle launcher"
"Mod+S" = "spawn noctalia msg panel-toggle control-center"
# Mod+Comma replaces Umbriel's default column consume-left bind.
"Mod+Comma" = "spawn noctalia msg settings-toggle"
"Alt+Tab" = "spawn noctalia msg window-switcher hold"
"Alt+Shift+Tab" = "spawn noctalia msg window-switcher hold reverse"
"Mod+Return" = "spawn alacritty"
"Mod+E" = "spawn luciole"

# Media and brightness keys routed through Noctalia so its OSDs show.
# allow_when_locked keeps them usable on the lock screen.
"XF86AudioRaiseVolume" = { action = "spawn noctalia msg volume-up", allow_when_locked = true }
"XF86AudioLowerVolume" = { action = "spawn noctalia msg volume-down", allow_when_locked = true }
"XF86AudioMute" = { action = "spawn noctalia msg volume-mute", allow_when_locked = true, repeat = false }
"XF86MonBrightnessUp" = { action = "spawn noctalia msg brightness-up", allow_when_locked = true }
"XF86MonBrightnessDown" = { action = "spawn noctalia msg brightness-down", allow_when_locked = true }

# Blur every window using the [appearance.blur] settings above.
[[window_rule]]
blur = true
blur_optimized = true

# Float Noctalia's settings window at a predictable size.
[[window_rule]]
match.app_id = "^dev.noctalia.Noctalia$"
default_floating = true
default_floating_size_px = { width = 1020, height = 900 }

# Blur Noctalia's bar, panels, notifications, dock and OSDs. Noctalia animates
# its own surfaces, so compositor layer animations stay off (the default).
[[layer_rule]]
match.namespace = "^noctalia-(bar-[^\"]+|notification|dock|panel|attached-panel|osd)$"
blur = true
blur_ignore_alpha = 0.6
blur_optimized = false
EOF

chown "$TARGET_USER:$TARGET_GROUP" "$CFG"
chmod 644 "$CFG"
ok "Umbriel config written: $CFG"

# ---------------------------------------------------------------------------
# 7. Validate the Umbriel installation and config
# ---------------------------------------------------------------------------
step 7 "Validate Umbriel installation and config"

[[ -f /usr/share/wayland-sessions/umbriel.desktop ]] \
    || fail "/usr/share/wayland-sessions/umbriel.desktop missing (ly needs it)"
ok "umbriel.desktop session file present"

command -v start-umbriel >/dev/null 2>&1 \
    || fail "start-umbriel session launcher not found in PATH"
ok "start-umbriel -> $(command -v start-umbriel)"

for bin in umbriel noctalia luciole alacritty; do
    command -v "$bin" >/dev/null 2>&1 || fail "'$bin' not found in PATH"
    ok "$bin -> $(command -v "$bin")"
done

if ! runuser -u "$TARGET_USER" -- umbriel config validate -c "$CFG"; then
    fail "umbriel config validate reported errors -- see diagnostics above"
fi
ok "Umbriel config is valid"

# ---------------------------------------------------------------------------
# 8. Enable ly on a free TTY
# ---------------------------------------------------------------------------
step 8 "Configure ly display manager"

LY_TTY=""
ACTIVE_LY="$(systemctl list-units --type=service --state=active --no-legend 'ly@tty*.service' 2>/dev/null | awk '{print $1}' | head -1)"
if [[ -n "$ACTIVE_LY" ]]; then
    LY_TTY="${ACTIVE_LY#ly@tty}"
    LY_TTY="${LY_TTY%.service}"
    ok "Reusing active ly instance: ly@tty${LY_TTY}.service"
elif systemctl is-enabled --quiet ly@tty2.service 2>/dev/null; then
    LY_TTY=2
    ok "Reusing enabled ly@tty2.service"
else
    LY_TTY=2
    CURRENT_TTY="$(tty | grep -oE '[0-9]+$' || true)"
    if [[ "$CURRENT_TTY" == "$LY_TTY" ]]; then
        LY_TTY=3
        warn "Current terminal is tty${CURRENT_TTY}; using tty${LY_TTY} for ly instead"
    fi
fi

for dm in lightdm sddm gdm lxdm xdm slim greetd; do
    if systemctl list-unit-files "${dm}.service" 2>/dev/null | grep -q "${dm}.service"; then
        systemctl disable "${dm}.service" >/dev/null 2>&1 || true
        ok "Disabled conflicting display manager: $dm"
    fi
done

LY_CFG=/etc/ly/config.ini
if [[ -f "$LY_CFG" ]]; then
    [[ -f "${LY_CFG}.bak" ]] || cp -a "$LY_CFG" "${LY_CFG}.bak"
    if grep -q '^box_title = ' "$LY_CFG"; then
        sed -i -E 's|^box_title = .*|box_title = "Umbriel + Noctalia"|' "$LY_CFG"
    else
        printf '%s\n' 'box_title = "Umbriel + Noctalia"' >> "$LY_CFG"
    fi
    ok "ly config tuned"
else
    warn "$LY_CFG not found; ly will use its built-in defaults"
fi

systemctl enable "ly@tty${LY_TTY}.service"
systemctl disable "getty@tty${LY_TTY}.service" 2>/dev/null || true
systemctl disable "autovt@tty${LY_TTY}.service" 2>/dev/null || true
ok "Enabled  : ly@tty${LY_TTY}.service"
ok "Disabled : getty@tty${LY_TTY}.service"

# ---------------------------------------------------------------------------
# 9. Final verification
# ---------------------------------------------------------------------------
step 9 "Final verification"
printf '    %s\n' "umbriel binary : $(command -v umbriel || echo MISSING)"
printf '    %s\n' "noctalia       : $(command -v noctalia || echo MISSING)"
printf '    %s\n' "luciole        : $(command -v luciole || echo MISSING)"
printf '    %s\n' "yay            : $(command -v yay || echo MISSING)"
printf '    %s\n' "ly service     : $(systemctl is-enabled "ly@tty${LY_TTY}.service" 2>/dev/null || echo unknown)"

GREEN=$'\033[1;32m'
RESET=$'\033[0m'
cat <<EOF

${GREEN}Setup complete.${RESET}

Next steps:
  1. Reboot:              sudo reboot
  2. At the ly login screen, log in as '${TARGET_USER}' and select 'Umbriel'
     from the session menu.
  3. Noctalia autostarts via the autostart array in ~/.config/umbriel/config.toml

Useful binds:
  Super+Space / Super+D   Noctalia launcher
  Super+S                 control center
  Super+,                 Noctalia settings
  Super+Return            alacritty
  Super+E                 luciole
  Alt+Tab                 Noctalia window switcher
  Super+Q                 close window
  Super+O                 workspace overview

Quick checks once logged in:
  umbriel --version
  umbriel config validate
  noctalia msg panel-toggle launcher
  tail -f ~/.cache/noctalia/noctalia.log

Note: Umbriel is still young. Configuration keys and behavior may change
between updates. Check the official docs if something looks different:
  https://docs.noctalia.dev/umbriel/
EOF
