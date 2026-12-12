#!/usr/bin/env bash
#
# Ly + Labwc + Noctalia desktop setup for Arch Linux
# Official repositories only (core/extra) -- no AUR.
#
# Intended for a brand-new Arch installation.
#
# Usage:
#   sudo bash setup-labwc-noctalia.sh
#
# What it does:
#   1. Full system upgrade (with warning)
#   2. Install labwc, noctalia, ly, xdg-user-dirs and a minimal Wayland stack
#      (no fuzzel -- Super+Space opens Noctalia's launcher/search)
#   3. Verify binaries
#   4. Prepare user config directories
#   5. Create the standard XDG user folders (~/Documents, ~/Downloads, ...)
#   6. Write ~/.config/labwc/rc.xml and autostart (Noctalia integration)
#   7. Validate the XML config
#   8. Optionally enable Ly for the next boot (--enable-ly)
#   9. Print verification / next steps
#
set -euo pipefail

export LC_ALL=C

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/desktop-setup.sh
source "$SCRIPT_DIR/lib/desktop-setup.sh"
parse_desktop_flags "$@"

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
    labwc                      # stacking Wayland compositor (Openbox-like)
    noctalia                   # desktop shell (in [extra])
    ly                         # TUI display manager
    xdg-user-dirs              # standard user folders
    alacritty                  # GPU-accelerated terminal
    xorg-xwayland              # X11 apps support
    xdg-desktop-portal         # portals framework
    xdg-desktop-portal-gtk     # file chooser, notifications, etc.
    xdg-desktop-portal-wlr     # screencast backend (labwc-portals.conf)
    wl-clipboard               # wl-copy / wl-paste
    grim                       # screenshot
    slurp                      # screen region selection
    brightnessctl              # brightness keys
    sound-theme-freedesktop    # shell sounds for Noctalia
    ttf-jetbrains-mono-nerd    # monospace font
    mesa                       # Mesa DRI drivers
    polkit                     # polkit agent / authentication
    dbus                       # session bus
    libxml2                    # provides xmllint for XML validation
    pipewire                   # audio server used by Noctalia
    pipewire-pulse             # PulseAudio compatibility for apps
    wireplumber                # PipeWire session/policy manager
)
# Note: labwc itself depends on seatd, because that package provides
# libseat.so. The seatd daemon is not used here: libseat uses the
# systemd/logind backend for the ly session.
pacman -S --needed --noconfirm "${PACKAGES[@]}"
ok "Packages installed"

# ---------------------------------------------------------------------------
# 3. Verify binaries
# ---------------------------------------------------------------------------
step 3 "Verify installed binaries"
for bin in labwc noctalia ly-dm xdg-user-dirs-update alacritty \
           grim slurp wl-copy brightnessctl xmllint; do
    command -v "$bin" >/dev/null 2>&1 || fail "'$bin' not found in PATH"
    ok "$bin -> $(command -v "$bin")"
done

[[ -f /usr/share/wayland-sessions/labwc.desktop ]] \
    || fail "/usr/share/wayland-sessions/labwc.desktop missing (ly needs it)"
ok "labwc.desktop session file present"

pacman -Q labwc noctalia ly xdg-user-dirs | sed 's/^/    /'

# ---------------------------------------------------------------------------
# 4. Prepare user config directories
# ---------------------------------------------------------------------------
step 4 "Prepare user config directories"
as_target install -d -m 755 \
    "$TARGET_HOME/.config/labwc" \
    "$TARGET_HOME/.config/noctalia" \
    "$TARGET_HOME/.local/state" \
    "$TARGET_HOME/Pictures/Screenshots"
ok "Config directories ready"

# ---------------------------------------------------------------------------
# 5. Create the standard user folders
# ---------------------------------------------------------------------------
step 5 "Create standard XDG user folders"

# Ensure ~/.config exists and is owned by the target user
as_target install -d -m 755 "$TARGET_HOME/.config"

# On a fresh install xdg-user-dirs-update creates the standard folders. On a
# re-run it may reset missing custom directories to $HOME, so only enforce the
# folders strictly on the first run.
FIRST_RUN=false
[[ -f "$TARGET_HOME/.config/user-dirs.dirs" ]] || FIRST_RUN=true

runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" LANG="${LANG:-C}" \
    xdg-user-dirs-update

for d in Desktop Documents Downloads Music Pictures Public Templates Videos; do
    if [[ -d "$TARGET_HOME/$d" ]]; then
        ok "$TARGET_HOME/$d"
    elif [[ "$FIRST_RUN" == true ]]; then
        fail "Folder ~/$d was not created"
    else
        warn "$TARGET_HOME/$d is missing; existing user-dirs.dirs left unchanged"
    fi
done
[[ -f "$TARGET_HOME/.config/user-dirs.dirs" ]] \
    || fail "$TARGET_HOME/.config/user-dirs.dirs was not created"
ok "$TARGET_HOME/.config/user-dirs.dirs written"
awk '/XDG_/ && n++ < 10 { print "    " $0 }' "$TARGET_HOME/.config/user-dirs.dirs"

# ---------------------------------------------------------------------------
# 6. Write Labwc config
# ---------------------------------------------------------------------------
step 6 "Stage and validate Labwc configuration"
CFG="$TARGET_HOME/.config/labwc/rc.xml"
write_labwc_config() (
    dest="$1"
    stage="$(mktemp -- "${dest%/*}/.labwc-setup.XXXXXX.${dest##*.}")"
    trap 'rm -f -- "$stage" "${AUTOSTART:-}"' EXIT
    autostart_dest="${dest%/*}/autostart"
    AUTOSTART="$(mktemp -- "${dest%/*}/.labwc-autostart.XXXXXX")"
    # Minimal Noctalia-friendly rc.xml (based on official Noctalia docs)
    cat > "$stage" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<labwc_config>
  <core>
    <gap>10</gap>
    <decoration>server</decoration>
  </core>

  <windowSwitcher preview="no" outlines="yes">
    <osd style="thumbnail"/>
  </windowSwitcher>

  <keyboard>
    <default />

    <!-- Noctalia integration keybinds -->
    <keybind key="W-space">
      <action name="Execute">
        <command>noctalia msg panel-toggle launcher</command>
      </action>
    </keybind>
    <keybind key="W-d">
      <!-- Replaces labwc's default ToggleShowDesktop bind. -->
      <action name="Execute">
        <command>noctalia msg panel-toggle launcher</command>
      </action>
    </keybind>
    <keybind key="W-s">
      <action name="Execute">
        <command>noctalia msg panel-toggle control-center</command>
      </action>
    </keybind>
    <keybind key="W-comma">
      <action name="Execute">
        <command>noctalia msg settings-toggle</command>
      </action>
    </keybind>

    <!-- Terminal -->
    <keybind key="W-Return">
      <action name="Execute">
        <command>alacritty</command>
      </action>
    </keybind>

    <!-- Media keys -->
    <keybind key="XF86AudioRaiseVolume">
      <action name="Execute">
        <command>noctalia msg volume-up</command>
      </action>
    </keybind>
    <keybind key="XF86AudioLowerVolume">
      <action name="Execute">
        <command>noctalia msg volume-down</command>
      </action>
    </keybind>
    <keybind key="XF86AudioMute">
      <action name="Execute">
        <command>noctalia msg volume-mute</command>
      </action>
    </keybind>
    <keybind key="XF86MonBrightnessUp">
      <action name="Execute">
        <command>noctalia msg brightness-up</command>
      </action>
    </keybind>
    <keybind key="XF86MonBrightnessDown">
      <action name="Execute">
        <command>noctalia msg brightness-down</command>
      </action>
    </keybind>
  </keyboard>
</labwc_config>
EOF

    # Autostart Noctalia (and optional session target)
    cat > "$AUTOSTART" <<'EOF'
# Noctalia desktop shell
noctalia

# Optional: integrate with systemd user session
# systemctl -q --no-block --user start labwc-session.target
EOF
    xmllint --noout "$stage"
    bash -n "$AUTOSTART"
    if [[ -L "$autostart_dest" || ( -e "$autostart_dest" && ! -f "$autostart_dest" ) ]]; then
        printf 'Refusing to replace non-regular config: %s\n' "$autostart_dest" >&2
        return 1
    fi
    publish_user_config "$stage" "$dest" 644
    publish_user_config "$AUTOSTART" "$autostart_dest" 644
)
as_target_writer write_labwc_config "$CFG" || fail "Labwc config setup failed; see diagnostics above"
ok "Validated config written: $CFG"

# ---------------------------------------------------------------------------
# 8. Optionally switch the next boot to Ly
# ---------------------------------------------------------------------------
step 8 "Login manager"
if [[ "$ENABLE_LY" == true ]]; then
    switch_to_ly || fail "Ly was not switched successfully; see diagnostics above"
    LOGIN_NEXT="Keep a recovery TTY available, then reboot and select Labwc in Ly."
else
    ok "Current login services left unchanged"
    LOGIN_NEXT="Select Labwc in your existing display manager, or start it from a TTY. To switch to Ly, rerun with --enable-ly."
fi

# ---------------------------------------------------------------------------
# 9. Final verification
# ---------------------------------------------------------------------------
step 9 "Final verification"
printf '    %s\n' "rc.xml XML     : $(xmllint --noout "$CFG" 2>/dev/null && echo PASS || echo FAIL)"

folders_ok=true
for d in Desktop Documents Downloads Music Pictures Public Templates Videos; do
    [[ -d "$TARGET_HOME/$d" ]] || folders_ok=false
done
printf '    %s\n' "user folders   : $([[ $folders_ok == true ]] && echo PASS || echo FAIL)"

printf '    %s\n' "labwc binary   : $(command -v labwc)"
printf '    %s\n' "noctalia       : $(command -v noctalia)"
printf '    %s\n' "config         : $CFG"

GREEN=$'\033[1;32m'
RESET=$'\033[0m'
cat <<EOF

${GREEN}Setup complete.${RESET}

Next steps:
  $LOGIN_NEXT
  Noctalia autostarts via ~/.config/labwc/autostart

Useful binds:
  Super+Space / Super+D   Noctalia launcher / search
  Super+S                 control center
  Super+,                 Noctalia settings
  Super+Return            alacritty

Quick checks once logged in:
  labwc --version
  noctalia msg panel-toggle launcher
  tail -f ~/.cache/noctalia/noctalia.log

To reload Labwc config later: labwc --reconfigure
EOF
