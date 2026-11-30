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

# ---------------------------------------------------------------------------
# 1. Full system upgrade
# ---------------------------------------------------------------------------
step 1 "Full system upgrade (pacman -Syu)"
warn "About to run a full system upgrade (pacman -Syu --noconfirm)."
warn "This is recommended for a brand-new install but can take a while and may require a reboot."
pacman -Syu --noconfirm
ok "System upgraded"

# ---------------------------------------------------------------------------
# 2. Install packages
# ---------------------------------------------------------------------------
step 2 "Install packages from official repos"
PACKAGES=(
    niri                       # scrollable tiling Wayland compositor
    noctalia                   # desktop shell (in [extra], no AUR needed)
    ly                         # TUI display manager
    xdg-user-dirs              # standard user folders (~/Documents, etc.)
    alacritty                  # GPU-accelerated terminal
    xwayland-satellite         # run X11 apps inside the Wayland session
    xdg-desktop-portal         # portals framework
    xdg-desktop-portal-gtk     # file chooser, notifications, etc.
    xdg-desktop-portal-wlr     # screencast fallback backend
    swaybg                     # wallpaper setter
    wl-clipboard               # wl-copy / wl-paste
    grim                       # screenshot
    slurp                      # screen region selection
    brightnessctl              # brightness keys (also used by ly)
    sound-theme-freedesktop    # shell sounds for Noctalia
    ttf-jetbrains-mono-nerd    # monospace font for the terminal
    mesa                       # Mesa DRI drivers (Intel HD 4600)
    seatd                      # seat management (niri dependency)
    polkit                     # polkit agent / authentication
    dbus                       # session bus
)
pacman -S --needed --noconfirm "${PACKAGES[@]}"
ok "Packages installed"

# No fuzzel is installed: Mod+D is bound to Noctalia's launcher/search below.

# NOTE: niri's shipped portals config prefers the GNOME backend for screencasting.
# For full screen-sharing support you can additionally install:
#   sudo pacman -S xdg-desktop-portal-gnome
# It pulls in GTK4/GNOME libraries, so it is left out of this minimal setup.

# ---------------------------------------------------------------------------
# 3. Verify binaries
# ---------------------------------------------------------------------------
step 3 "Verify installed binaries"
for bin in niri niri-session noctalia ly-dm xdg-user-dirs-update alacritty \
           xwayland-satellite grim slurp wl-copy swaybg brightnessctl; do
    command -v "$bin" >/dev/null 2>&1 || fail "'$bin' not found in PATH"
    ok "$bin -> $(command -v "$bin")"
done

[[ -f /usr/share/wayland-sessions/niri.desktop ]] \
    || fail "/usr/share/wayland-sessions/niri.desktop missing (ly needs it)"
ok "niri.desktop session file present"

pacman -Q niri noctalia ly xdg-user-dirs | sed 's/^/    /'

# ---------------------------------------------------------------------------
# 4. Prepare user config directories
# ---------------------------------------------------------------------------
step 4 "Prepare user config directories"
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" \
    "$TARGET_HOME/.config/niri" \
    "$TARGET_HOME/.config/noctalia" \
    "$TARGET_HOME/.local/state" \
    "$TARGET_HOME/Pictures/Screenshots"
ok "Config directories ready"

# ---------------------------------------------------------------------------
# 5. Create the standard user folders
# ---------------------------------------------------------------------------
step 5 "Create standard XDG user folders"

# Ensure ~/.config exists and is owned by the target user before
# xdg-user-dirs-update tries to write ~/.config/user-dirs.dirs
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" "$TARGET_HOME/.config"

runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" LANG="${LANG:-C}" \
    xdg-user-dirs-update

for d in Desktop Documents Downloads Music Pictures Public Templates Videos; do
    [[ -d "$TARGET_HOME/$d" ]] || fail "Folder ~/$d was not created"
    ok "~/$d"
done
[[ -f "$TARGET_HOME/.config/user-dirs.dirs" ]] \
    || fail "~/.config/user-dirs.dirs was not created"
ok "~/.config/user-dirs.dirs written"
sed 's/^/    /' "$TARGET_HOME/.config/user-dirs.dirs" | grep -E 'XDG_' | head -10

# ---------------------------------------------------------------------------
# 6. Write niri config
# ---------------------------------------------------------------------------
step 6 "Write ~/.config/niri/config.kdl"
CFG="$TARGET_HOME/.config/niri/config.kdl"

# Start from niri's own shipped default config, so every setting is valid
# for the installed niri version. Back up any existing user config.
if [[ -f "$CFG" ]]; then
    cp -a "$CFG" "${CFG}.bak.$(date +%Y%m%d%H%M%S)"
    warn "Existing config backed up: ${CFG}.bak.*"
fi

[[ -f /usr/share/doc/niri/default-config.kdl ]] || fail "niri default config missing"
install -m 644 -o "$TARGET_USER" -g "$TARGET_GROUP" \
    /usr/share/doc/niri/default-config.kdl "$CFG"

# Replace the default waybar autostart with Noctalia (idempotent).
sed -i 's|^spawn-at-startup "waybar"$|spawn-at-startup "noctalia"|' "$CFG"

# Insert Noctalia keybinds inside the existing `binds { ... }` block
# only if not already present.
KEYBIND_MARKER="// ---- Noctalia keybinds (added by setup script) ----"
if ! grep -qF "$KEYBIND_MARKER" "$CFG"; then
    KEYBIND_SNIPPET="$(mktemp)"
    cat > "$KEYBIND_SNIPPET" <<'EOF'
    // ---- Noctalia keybinds (added by setup script) ----
    // Mod+D opens Noctalia's launcher, i.e. its search box.
    Mod+D            { spawn-sh "noctalia msg panel-toggle launcher"; }
    Mod+Space        { spawn-sh "noctalia msg panel-toggle launcher"; }
    Mod+S            { spawn-sh "noctalia msg panel-toggle control-center"; }
    Mod+Shift+Comma  { spawn-sh "noctalia msg settings-toggle"; }
    Alt+Tab          { spawn-sh "noctalia msg window-switcher hold"; }
    Alt+Shift+Tab    { spawn-sh "noctalia msg window-switcher hold reverse"; }
EOF
    # More tolerant match for the binds block
    if grep -q '^[[:space:]]*binds[[:space:]]*{$' "$CFG"; then
        sed -i '/^[[:space:]]*binds[[:space:]]*{$/r '"$KEYBIND_SNIPPET" "$CFG"
        ok "Noctalia keybinds inserted"
    else
        warn "Could not find a 'binds {' block -- keybinds not inserted. Add manually if needed."
    fi
    rm -f "$KEYBIND_SNIPPET"
else
    ok "Noctalia keybinds already present"
fi

# Remove niri's default Mod+D fuzzel bind (fuzzel is not installed).
sed -i '/^[[:space:]]*Mod+D[[:space:]].*spawn[[:space:]]*"fuzzel".*/d' "$CFG"

# Append the official Noctalia integration snippets only if missing.
INTEGRATION_MARKER="// ---- Noctalia integration (added by setup script) ----"
if ! grep -qF "$INTEGRATION_MARKER" "$CFG"; then
    cat >> "$CFG" <<'EOF'

// ---- Noctalia integration (added by setup script) ----
window-rule {
    geometry-corner-radius 20
    clip-to-geometry true
}
window-rule {
    match app-id="dev.noctalia.Noctalia"
    open-floating true
    default-column-width { fixed 1080; }
    default-window-height { fixed 920; }
}
debug {
    honor-xdg-activation-with-invalid-serial
}
layer-rule {
    match namespace="^noctalia-backdrop"
    place-within-backdrop true
}
EOF
    ok "Noctalia integration block added"
else
    ok "Noctalia integration block already present"
fi
chown "$TARGET_USER:$TARGET_GROUP" "$CFG"
chmod 644 "$CFG"

grep -n 'spawn-at-startup' "$CFG" | sed 's/^/    /'
grep -n 'noctalia msg' "$CFG" | sed 's/^/    /'
ok "Config written: $CFG"

# ---------------------------------------------------------------------------
# 7. Validate the config
# ---------------------------------------------------------------------------
step 7 "Validate niri configuration"
if ! runuser -u "$TARGET_USER" -- niri validate -c "$CFG"; then
    fail "niri validate reported errors -- see output above"
fi
ok "niri config is valid"

# ---------------------------------------------------------------------------
# 8. Enable ly on a free TTY
# ---------------------------------------------------------------------------
step 8 "Configure ly display manager"

# Reuse an already active/enabled ly instance instead of creating a second one.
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

# Disable any other display manager that might be enabled.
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
        sed -i -E 's|^box_title = .*|box_title = "Niri + Noctalia"|' "$LY_CFG"
    else
        printf '%s\n' 'box_title = "Niri + Noctalia"' >> "$LY_CFG"
    fi
    ok "ly config tuned: $LY_CFG"
else
    warn "$LY_CFG not found; ly will use its built-in defaults"
fi

# ly detects Niri automatically from /usr/share/wayland-sessions/niri.desktop.
systemctl enable "ly@tty${LY_TTY}.service"
systemctl disable "getty@tty${LY_TTY}.service" 2>/dev/null || true
systemctl disable "autovt@tty${LY_TTY}.service" 2>/dev/null || true
ok "Enabled  : ly@tty${LY_TTY}.service"
ok "Disabled : getty@tty${LY_TTY}.service"

if grep -Rqs 'pam_systemd.so' /etc/pam.d/ly /etc/pam.d/system-login /etc/pam.d/login 2>/dev/null; then
    ok "PAM stack includes pam_systemd.so (needed for niri-session)"
else
    warn "Could not confirm pam_systemd.so in ly's PAM stack; check /etc/pam.d/ly"
fi

# ---------------------------------------------------------------------------
# 9. Final verification
# ---------------------------------------------------------------------------
step 9 "Final verification"
printf '    %s\n' "niri validate  : $(runuser -u "$TARGET_USER" -- niri validate -c "$CFG" >/dev/null 2>&1 && echo PASS || echo FAIL)"

folders_ok=true
for d in Desktop Documents Downloads Music Pictures Public Templates Videos; do
    [[ -d "$TARGET_HOME/$d" ]] || folders_ok=false
done
printf '    %s\n' "user folders   : $([[ $folders_ok == true ]] && echo PASS || echo FAIL)"

printf '    %s\n' "ly service     : $(systemctl is-enabled "ly@tty${LY_TTY}.service" 2>/dev/null || echo unknown)"
GETTY_STATE="$(systemctl is-enabled "getty@tty${LY_TTY}.service" 2>/dev/null || true)"
printf '    %s\n' "getty on tty${LY_TTY} : ${GETTY_STATE:-disabled}"
printf '    %s\n' "niri session   : $(command -v niri-session)"
printf '    %s\n' "noctalia       : $(command -v noctalia)"
printf '    %s\n' "config         : $CFG"

cat <<EOF

\033[1;32mSetup complete.\033[0m

Next steps:
  1. Reboot:              sudo reboot
  2. At the ly login screen, log in as '${TARGET_USER}' and select 'Niri'
     from the session menu (it is detected automatically).
  3. Noctalia autostarts through: spawn-at-startup "noctalia"

Quick checks once logged in:
  niri msg outputs
  niri msg layers
  noctalia msg panel-toggle launcher
  tail -f ~/.local/state/ly-session.log
  tail -f ~/.cache/noctalia/noctalia.log

Useful binds:
  Super+T  terminal      Super+D  launcher      Super+Space  Noctalia launcher
  Super+S  control center  Super+Shift+Comma  Noctalia settings
  Alt+Tab  window switcher  Super+Q  close window  Super+Shift+E  exit niri
EOF
