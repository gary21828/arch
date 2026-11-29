#!/usr/bin/env bash
#
# Thunar setup for the Niri + Noctalia desktop (converted from setup-thunar.txt)
#
# Usage: sudo bash setup-thunar.sh
#
# What it does:
#   1. Install Thunar and all helpers from setup-thunar.txt
#      (cifs-utils is listed explicitly; gvfs-smb already pulls it in)
#   2. Prepare the Samba client prerequisites (/etc/samba/smb.conf + cifs module)
#   3. Enable avahi-daemon (and udisks2 / GVfs for removable media)
#   4. Add `spawn-at-startup "thunar" "--daemon"` to niri
#   5. Bind Mod+E to Thunar (replacing any previous Mod+E bind)
#   6. Validate the niri config and verify the result
#
# NOTE: the package list from setup-thunar.txt is intentionally kept intact.
# It is large (~85 new packages here) mainly because ffmpegthumbnailer pulls
# in FFmpeg and its codec libraries, and gvfs-smb pulls in Samba client libs.
# For a leaner install, drop ffmpegthumbnailer/tumbler/gvfs-smb/avahi and the
# keyring packages, keeping just: thunar gvfs thunar-volman.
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

TARGET_USER="${SUDO_USER:-}"
if [[ -z "$TARGET_USER" || "$TARGET_USER" == "root" ]]; then
    TARGET_USER="$(awk -F: '$3 >= 1000 && $3 < 65534 { print $1; exit }' /etc/passwd)"
fi
[[ -n "$TARGET_USER" ]] || fail "Could not determine target user"
getent passwd "$TARGET_USER" >/dev/null || fail "User '$TARGET_USER' not found"

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
TARGET_GROUP="$(id -gn "$TARGET_USER")"
[[ -d "$TARGET_HOME" ]] || fail "Home '$TARGET_HOME' does not exist"

TARGET_UID="$(id -u "$TARGET_USER")"
RUNTIME_DIR="/run/user/$TARGET_UID"
BUS="unix:path=$RUNTIME_DIR/bus"
[[ -S "$RUNTIME_DIR/bus" ]] || warn "Session bus socket $RUNTIME_DIR/bus not found yet"

ok "Target user: $TARGET_USER ($TARGET_HOME)"

# ---------------------------------------------------------------------------
# 1. Install packages (exactly as listed in setup-thunar.txt)
# ---------------------------------------------------------------------------
step 1 "Install Thunar and helpers (official repos only)"
PACKAGES=(
    thunar
    gvfs
    gvfs-mtp
    thunar-volman
    tumbler
    ffmpegthumbnailer
    thunar-archive-plugin
    xarchiver
    gvfs-smb
    avahi
    gnome-keyring
    seahorse
    cifs-utils                 # explicit: gvfs-smb -> smbclient -> cifs-utils
)
pacman -S --needed --noconfirm "${PACKAGES[@]}"
ok "Packages installed"

# ---------------------------------------------------------------------------
# 2. Samba client prerequisites
# ---------------------------------------------------------------------------
step 2 "Prepare Samba client prerequisites"

# smbclient (via gvfs-smb) expects /etc/samba/smb.conf to exist. An empty
# file is enough for client-only use; never overwrite an existing config.
install -d -m 755 /etc/samba
if [[ -f /etc/samba/smb.conf ]]; then
    ok "/etc/samba/smb.conf already present"
else
    touch /etc/samba/smb.conf
    ok "Created empty /etc/samba/smb.conf"
fi
chmod 644 /etc/samba/smb.conf

# ArchWiki recommends loading the cifs kernel module after installing
# cifs-utils/smbclient. Do it now and make it persistent across reboots.
install -d -m 755 /etc/modules-load.d
if grep -q '^cifs$' /etc/modules-load.d/cifs.conf 2>/dev/null; then
    ok "cifs module already configured to load at boot"
else
    printf 'cifs\n' > /etc/modules-load.d/cifs.conf
    ok "Added cifs to /etc/modules-load.d/cifs.conf"
fi
modprobe cifs 2>/dev/null || warn "Could not load cifs module now (will load at next boot)"

# ---------------------------------------------------------------------------
# 3. Enable services
# ---------------------------------------------------------------------------
step 3 "Enable avahi-daemon and removable-media services"
systemctl enable --now avahi-daemon.service
ok "avahi-daemon.service : $(systemctl is-active avahi-daemon.service)"

# Thunar needs udisks2 + the GVfs volume monitor to list/mount USB sticks.
systemctl enable --now udisks2.service
ok "udisks2.service      : $(systemctl is-active udisks2.service)"

runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="$RUNTIME_DIR" \
    DBUS_SESSION_BUS_ADDRESS="$BUS" HOME="$TARGET_HOME" \
    systemctl --user daemon-reload

for svc in gvfs-daemon.service gvfs-udisks2-volume-monitor.service; do
    runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="$RUNTIME_DIR" \
        DBUS_SESSION_BUS_ADDRESS="$BUS" HOME="$TARGET_HOME" \
        systemctl --user enable --now "$svc" || warn "Could not start $svc"
    STATE="$(runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="$RUNTIME_DIR" \
        DBUS_SESSION_BUS_ADDRESS="$BUS" HOME="$TARGET_HOME" \
        systemctl --user is-active "$svc" 2>/dev/null || true)"
    ok "$svc : $STATE"
done

# ---------------------------------------------------------------------------
# 4. Configure niri
# ---------------------------------------------------------------------------
step 4 "Add Thunar autostart and Mod+E bind to niri"
CFG="$TARGET_HOME/.config/niri/config.kdl"
if [[ ! -f "$CFG" ]]; then
    fail "$CFG not found -- run setup-niri-noctalia.sh first"
fi

cp -a "$CFG" "${CFG}.bak.$(date +%Y%m%d%H%M%S)"
warn "Existing niri config backed up: ${CFG}.bak.*"

# Start Thunar as a daemon at compositor startup (needed by thunar-volman).
if grep -q '^spawn-at-startup "thunar" "--daemon"$' "$CFG"; then
    ok "Thunar autostart already present"
else
    printf '%s\n' 'spawn-at-startup "thunar" "--daemon"' >> "$CFG"
    ok "Autostart line added"
fi

# Remove any existing Mod+E bind (e.g. Luciole) so there is no conflict.
# The pattern deliberately does NOT match Mod+Escape.
sed -i -E '/^[[:space:]]*Mod\+E([ {]|$)/d' "$CFG"

SNIPPET="$(mktemp)"
printf '    Mod+E { spawn "thunar"; }\n' > "$SNIPPET"
sed -i '/^binds {$/r '"$SNIPPET" "$CFG"
rm -f "$SNIPPET"
chown "$TARGET_USER:$TARGET_GROUP" "$CFG"
chmod 644 "$CFG"

grep -nE 'spawn-at-startup "thunar"|Mod\+E \{' "$CFG" | sed 's/^/    /'

# ---------------------------------------------------------------------------
# 5. Validate the config
# ---------------------------------------------------------------------------
step 5 "Validate niri configuration"
if ! runuser -u "$TARGET_USER" -- niri validate -c "$CFG"; then
    fail "niri validate reported errors -- see output above"
fi
ok "niri config is valid"

# ---------------------------------------------------------------------------
# 6. Verification
# ---------------------------------------------------------------------------
step 6 "Verification"
command -v thunar | sed 's/^/    thunar binary : /'
pacman -Q thunar thunar-volman tumbler ffmpegthumbnailer gvfs-smb avahi \
    gnome-keyring seahorse cifs-utils 2>/dev/null | sed 's/^/    /'
[[ -x /usr/lib/gvfs/gvfsd-smb ]] && ok "gvfsd-smb backend installed"
printf '    %s\n' "smb.conf        : $([[ -f /etc/samba/smb.conf ]] && echo present || echo MISSING)"
printf '    %s\n' "cifs module     : $(grep -q '^cifs' /proc/modules && echo loaded || echo 'not loaded (loads at boot)')"
printf '    %s\n' "avahi-daemon    : $(systemctl is-active avahi-daemon.service 2>/dev/null || echo unknown)"
printf '    %s\n' "udisks2         : $(systemctl is-active udisks2.service 2>/dev/null || echo unknown)"
printf '    %s\n' "niri validate   : $(runuser -u "$TARGET_USER" -- niri validate -c "$CFG" >/dev/null 2>&1 && echo PASS || echo FAIL)"

cat <<EOF

\033[1;32mDone.\033[0m

- Thunar installed; Mod+E opens it.
- Thunar autostarts in daemon mode on the next niri login (needed for
  thunar-volman to auto-mount USB sticks).
- To apply the autostart right now: log out and back in, or run manually:
    thunar --daemon &
  (niri's 'reload-config' does not re-run spawn-at-startup.)

SMB network shares:
  In Thunar press Ctrl+L and enter:  smb://servername/share
  Requires gvfs-smb, avahi-daemon and /etc/samba/smb.conf (all set up above).

If you prefer a much smaller install, the essential Thunar-only set is:
  sudo pacman -S --needed thunar gvfs thunar-volman
EOF
