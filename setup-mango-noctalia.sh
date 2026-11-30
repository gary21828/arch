#!/usr/bin/env bash
#
# Ly + MangoWM + Noctalia desktop setup for Arch Linux
# Official repositories only (core/extra) -- no AUR.
#
# This mirrors setup-niri-noctalia.sh, with MangoWM instead of Niri.
# mangowm is available in Arch's [extra] repo (no AUR helper needed).
#
# Intended for a brand-new Arch installation.
#
# Usage:
#   sudo bash setup-mango-noctalia.sh
#
# What it does:
#   1. Full system upgrade (with warning)
#   2. Install mangowm, noctalia, ly, xdg-user-dirs and a minimal Wayland stack
#      (no fuzzel -- Super+D opens Noctalia's launcher/search)
#   3. Verify binaries
#   4. Prepare user config directories
#   5. Create the standard XDG user folders (~/Documents, ~/Downloads, ...)
#   6. Write ~/.config/mango/config.conf
#      (based on the distro default /etc/mango/config.conf)
#   7. Validate it with `mango -c ... -p`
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
    mangowm                    # the Wayland compositor (in [extra])
    noctalia                   # desktop shell (in [extra], no AUR needed)
    ly                         # TUI display manager
    xdg-user-dirs              # standard user folders (~/Documents, etc.)
    alacritty                  # GPU-accelerated terminal
    xdg-desktop-portal         # portals framework
    xdg-desktop-portal-gtk     # file chooser, notifications, etc.
    xdg-desktop-portal-wlr     # screencast backend used by mango-portals.conf
    swaybg                     # wallpaper setter
    wl-clipboard               # wl-copy / wl-paste
    grim                       # screenshot
    slurp                      # screen region selection
    brightnessctl              # brightness keys (also used by ly)
    sound-theme-freedesktop    # shell sounds for Noctalia
    ttf-jetbrains-mono-nerd     # monospace font for the terminal
    mesa                       # Mesa DRI drivers (Intel HD 4600)
    polkit                     # polkit agent / authentication
    dbus                       # session bus
)
# Note: Mango has XWayland built in (xorg-xwayland dependency), so the
# niri-specific xwayland-satellite is not needed. seatd is pulled in as a
# mangowm dependency.
pacman -S --needed --noconfirm "${PACKAGES[@]}"
ok "Packages installed"

# No fuzzel is installed: Super+D is bound to Noctalia's launcher/search below.

# NOTE: Mango's shipped portals config (mango-portals.conf) selects the GTK
# backend by default and wlr for screencast/screenshot. Both are installed.

# ---------------------------------------------------------------------------
# 3. Verify binaries
# ---------------------------------------------------------------------------
step 3 "Verify installed binaries"
for bin in mango mmsg noctalia ly-dm xdg-user-dirs-update alacritty \
           grim slurp wl-copy swaybg brightnessctl; do
    command -v "$bin" >/dev/null 2>&1 || fail "'$bin' not found in PATH"
    ok "$bin -> $(command -v "$bin")"
done

[[ -f /usr/share/wayland-sessions/mango.desktop ]] \
    || fail "/usr/share/wayland-sessions/mango.desktop missing (ly needs it)"
ok "mango.desktop session file present"

pacman -Q mangowm noctalia ly xdg-user-dirs | sed 's/^/    /'

# ---------------------------------------------------------------------------
# 4. Prepare user config directories
# ---------------------------------------------------------------------------
step 4 "Prepare user config directories"
install -d -m 755 -o "$TARGET_USER" -g "$TARGET_GROUP" \
    "$TARGET_HOME/.config/mango" \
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
# 6. Write Mango config
# ---------------------------------------------------------------------------
step 6 "Write ~/.config/mango/config.conf"
CFG="$TARGET_HOME/.config/mango/config.conf"

# Start from Mango's own distro default config. Back up any existing config.
if [[ -f "$CFG" ]]; then
    cp -a "$CFG" "${CFG}.bak.$(date +%Y%m%d%H%M%S)"
    warn "Existing config backed up: ${CFG}.bak.*"
fi

[[ -f /etc/mango/config.conf ]] || fail "/etc/mango/config.conf missing"
install -m 644 -o "$TARGET_USER" -g "$TARGET_GROUP" \
    /etc/mango/config.conf "$CFG"

# Disable Mango's layer animations: Noctalia animates its own surfaces.
# Only touch the line if it exists; otherwise append it.
if grep -q '^layer_animations=' "$CFG"; then
    sed -i 's/^layer_animations=.*/layer_animations=0/' "$CFG"
else
    echo 'layer_animations=0' >> "$CFG"
fi

# Remove dead default binds (rofi/foot are not installed), rofi layer rules,
# and the default Alt+Tab bind which would conflict with Noctalia's switcher.
# More precise patterns to avoid accidental deletions.
sed -i \
    -e '/^bind=.*rofi/d' \
    -e '/^bind=.*spawn,foot/d' \
    -e '/^bind=ALT,Tab,/d' \
    "$CFG"

# Append the official Noctalia-for-Mango integration settings and keybinds
# only if not already present (idempotent).
MARKER="# ---- Noctalia integration (added by setup script) ----"
if ! grep -qF "$MARKER" "$CFG"; then
    cat >> "$CFG" <<'EOF'

# ---- Noctalia integration (added by setup script) ----
# Autostart the shell once when Mango starts.
exec_once=noctalia

# Super+D opens Noctalia's launcher (its unified search box).
bind=SUPER,d,spawn,noctalia msg panel-toggle launcher
bind=SUPER,space,spawn,noctalia msg panel-toggle launcher
bind=SUPER,s,spawn,noctalia msg panel-toggle control-center
bind=SUPER,comma,spawn,noctalia msg settings-toggle
bind=ALT,Tab,spawn,noctalia msg window-switcher hold
bind=ALT+SHIFT,Tab,spawn,noctalia msg window-switcher hold reverse

# Terminal.
bind=SUPER,Return,spawn,alacritty

# Media keys.
bind=NONE,XF86AudioRaiseVolume,spawn,noctalia msg volume-up
bind=NONE,XF86AudioLowerVolume,spawn,noctalia msg volume-down
bind=NONE,XF86AudioMute,spawn,noctalia msg volume-mute
bind=NONE,XF86MonBrightnessUp,spawn,noctalia msg brightness-up
bind=NONE,XF86MonBrightnessDown,spawn,noctalia msg brightness-down
EOF
    ok "Noctalia integration block added"
else
    ok "Noctalia integration block already present"
fi
chown "$TARGET_USER:$TARGET_GROUP" "$CFG"
chmod 644 "$CFG"

grep -n 'exec_once=noctalia\|layer_animations=0\|noctalia msg' "$CFG" | sed 's/^/    /'
ok "Config written: $CFG"

# ---------------------------------------------------------------------------
# 7. Validate the config
# ---------------------------------------------------------------------------
step 7 "Validate Mango configuration"
if ! runuser -u "$TARGET_USER" -- mango -c "$CFG" -p; then
    fail "mango -p reported errors -- see output above"
fi
ok "Mango config is valid"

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
        sed -i -E 's|^box_title = .*|box_title = "Mango + Noctalia"|' "$LY_CFG"
    else
        printf '%s\n' 'box_title = "Mango + Noctalia"' >> "$LY_CFG"
    fi
    ok "ly config tuned: $LY_CFG"
else
    warn "$LY_CFG not found; ly will use its built-in defaults"
fi

# ly detects Mango automatically from /usr/share/wayland-sessions/mango.desktop.
systemctl enable "ly@tty${LY_TTY}.service"
systemctl disable "getty@tty${LY_TTY}.service" 2>/dev/null || true
systemctl disable "autovt@tty${LY_TTY}.service" 2>/dev/null || true
ok "Enabled  : ly@tty${LY_TTY}.service"
ok "Disabled : getty@tty${LY_TTY}.service"

if grep -Rqs 'pam_systemd.so' /etc/pam.d/ly /etc/pam.d/system-login /etc/pam.d/login 2>/dev/null; then
    ok "PAM stack includes pam_systemd.so"
else
    warn "Could not confirm pam_systemd.so in ly's PAM stack; check /etc/pam.d/ly"
fi

# ---------------------------------------------------------------------------
# 9. Final verification
# ---------------------------------------------------------------------------
step 9 "Final verification"
printf '    %s\n' "mango -p      : $(runuser -u "$TARGET_USER" -- mango -c "$CFG" -p >/dev/null 2>&1 && echo PASS || echo FAIL)"

folders_ok=true
for d in Desktop Documents Downloads Music Pictures Public Templates Videos; do
    [[ -d "$TARGET_HOME/$d" ]] || folders_ok=false
done
printf '    %s\n' "user folders  : $([[ $folders_ok == true ]] && echo PASS || echo FAIL)"

printf '    %s\n' "ly service    : $(systemctl is-enabled "ly@tty${LY_TTY}.service" 2>/dev/null || echo unknown)"
GETTY_STATE="$(systemctl is-enabled "getty@tty${LY_TTY}.service" 2>/dev/null || true)"
printf '    %s\n' "getty tty${LY_TTY}  : ${GETTY_STATE:-disabled}"
printf '    %s\n' "mango binary  : $(command -v mango)"
printf '    %s\n' "noctalia      : $(command -v noctalia)"
printf '    %s\n' "config        : $CFG"

cat <<EOF

\033[1;32mSetup complete.\033[0m

Next steps:
  1. Reboot:              sudo reboot
  2. At the ly login screen, log in as '${TARGET_USER}' and select 'Mango'
     from the session menu (detected from mango.desktop automatically).
  3. Noctalia autostarts through: exec_once=noctalia

Useful binds:
  Super+D / Super+Space  Noctalia launcher / search
  Super+S  control center      Super+,  Noctalia settings
  Super+Return  alacritty      Alt+Tab  Noctalia window switcher
  Alt+Q  close window          Super+M  quit Mango

Quick checks once logged in:
  mmsg get keymode
  noctalia msg panel-toggle launcher
  tail -f ~/.cache/noctalia/noctalia.log
EOF
