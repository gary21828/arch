#!/usr/bin/env bash
#
# Thunar setup for the Niri / MangoWM + Noctalia desktop (converted from setup-thunar.txt)
#
# Usage: sudo bash setup-thunar.sh
#
# What it does:
#   1. Install Thunar and all helpers from setup-thunar.txt
#      (cifs-utils is listed explicitly; gvfs-smb already pulls it in)
#   2. Prepare the Samba client prerequisites (/etc/samba/smb.conf + cifs module)
#   3. Enable avahi-daemon (and udisks2 / GVfs for removable media)
#   4. Add a Thunar daemon autostart and bind Super+E to Thunar in niri
#      and/or MangoWM (replacing any previous Super+E bind)
#   5. Validate the config(s) and verify the result
#
# NOTE: the package list from setup-thunar.txt is intentionally kept intact.
# It is large (~85 new packages here) mainly because ffmpegthumbnailer pulls
# in FFmpeg and its codec libraries, and gvfs-smb pulls in Samba client libs.
# For a leaner install, drop ffmpegthumbnailer/tumbler/gvfs-smb/avahi and the
# keyring packages, keeping just: thunar gvfs thunar-volman.
#
set -euo pipefail

export LC_ALL=C

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/desktop-setup.sh
source "$SCRIPT_DIR/lib/desktop-setup.sh"

SKIP_SHORTCUTS=false
while (( $# )); do
    case "$1" in
        --no-keybinds) SKIP_SHORTCUTS=true ;;
        -h|--help)
            printf 'Usage: sudo bash %s [--no-keybinds]\n' "$0"
            printf 'Installs Thunar even without Niri or Mango. --no-keybinds leaves existing configs unchanged.\n'
            exit 0
            ;;
        *)
            printf 'Unknown option: %s (see --help)\n' "$1" >&2
            exit 2
            ;;
    esac
    shift
done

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
    warn "No reliable SUDO_USER; fell back to '$TARGET_USER'. Verify this is correct."
fi
[[ -n "$TARGET_USER" ]] || fail "Could not determine target user"
getent passwd "$TARGET_USER" >/dev/null || fail "User '$TARGET_USER' not found"

TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
[[ -d "$TARGET_HOME" ]] || fail "Home '$TARGET_HOME' does not exist"

TARGET_UID="$(id -u "$TARGET_USER")"
RUNTIME_DIR="/run/user/$TARGET_UID"
BUS="unix:path=$RUNTIME_DIR/bus"

if [[ ! -S "$RUNTIME_DIR/bus" ]]; then
    warn "Session bus socket $RUNTIME_DIR/bus not found."
    warn "Log into a graphical session as '$TARGET_USER' first, then re-run for full gvfs support."
fi

ok "Target user: $TARGET_USER ($TARGET_HOME)"

# ---------------------------------------------------------------------------
# 1. Install packages (exactly as listed in setup-thunar.txt)
# ---------------------------------------------------------------------------
step 1 "Install Thunar and helpers (official repos only)"
PACKAGES=(
    thunar
    gvfs
    gvfs-mtp
    udisks2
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

# ArchWiki recommends loading the cifs kernel module after installing
# cifs-utils/smbclient. Do it now and make it persistent across reboots.
install -d -m 755 /etc/modules-load.d
if grep -q '^cifs$' /etc/modules-load.d/cifs.conf 2>/dev/null; then
    ok "cifs module already configured to load at boot"
else
    printf '\ncifs\n' >> /etc/modules-load.d/cifs.conf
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

# Only attempt user services if the session bus exists
if [[ -S "$RUNTIME_DIR/bus" ]]; then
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
else
    warn "Skipping user gvfs services (no active session bus). Re-run after logging in."
fi

# ---------------------------------------------------------------------------
# 4. Optionally configure Niri and/or MangoWM
# ---------------------------------------------------------------------------
step 4 "Configure optional Thunar shortcuts"
CFG="$TARGET_HOME/.config/niri/config.kdl"
MANGO_CFG="$TARGET_HOME/.config/mango/config.conf"
NIRI_UPDATED=false
MANGO_UPDATED=false

write_niri_thunar_config() (
    dest="$1"
    stage="$(mktemp -- "${dest%/*}/.thunar-setup.XXXXXX.kdl")"
    trap 'rm -f -- "$stage" "${snippet:-}"' EXIT
    cp -- "$dest" "$stage"

    if ! grep -qE '^[[:space:]]*spawn-at-startup "thunar" "--daemon"[[:space:]]*$' "$stage"; then
        printf '\n%s\n' 'spawn-at-startup "thunar" "--daemon"' >> "$stage"
    fi

    # Only replace a complete single-line bind. Leave complex existing
    # bindings alone, rather than removing part of a KDL node.
    sed -i -E '/^[[:space:]]*Mod\+E([[:space:]]|\{).*\{.*\}[[:space:]]*(\/\/.*)?$/d' "$stage"
    if grep -qE '^[[:space:]]*Mod\+E([[:space:]]|\{|$)' "$stage" ||
        ! grep -q '^[[:space:]]*binds[[:space:]]*{$' "$stage"; then
        printf 'The Niri bind needs a manual edit. Leaving %s unchanged.\n' "$dest" >&2
        return 1
    fi
    snippet="$(mktemp -- "${dest%/*}/.thunar-bind.XXXXXX")"
    printf '    Mod+E { spawn "thunar"; }\n' > "$snippet"
    sed -i '/^[[:space:]]*binds[[:space:]]*{$/r '"$snippet" "$stage"
    niri validate -c "$stage"
    if ! cmp -s -- "$stage" "$dest"; then
        publish_user_config "$stage" "$dest" "$(stat -c '%a' -- "$dest")"
    fi
)

write_mango_thunar_config() (
    dest="$1"
    stage="$(mktemp -- "${dest%/*}/.thunar-setup.XXXXXX.conf")"
    trap 'rm -f -- "$stage"' EXIT
    cp -- "$dest" "$stage"

    if ! grep -qE '^[[:space:]]*exec_once=thunar([[:space:]]|$)' "$stage"; then
        printf '\nexec_once=thunar --daemon\n' >> "$stage"
    fi
    if ! grep -qE '^[[:space:]]*bind=SUPER,e,spawn,thunar([[:space:]]|$)' "$stage"; then
        sed -i -E '/^[[:space:]]*bind=SUPER,e,/d' "$stage"
        printf 'bind=SUPER,e,spawn,thunar\n' >> "$stage"
    fi
    mango -c "$stage" -p
    if ! cmp -s -- "$stage" "$dest"; then
        publish_user_config "$stage" "$dest" "$(stat -c '%a' -- "$dest")"
    fi
)

configure_thunar_shortcuts() {
    if [[ "$SKIP_SHORTCUTS" == true ]]; then
        ok "Shortcut configuration skipped (--no-keybinds)"
    else
        if [[ -f "$CFG" ]]; then
            if command -v niri >/dev/null && as_target_writer write_niri_thunar_config "$CFG"; then
                NIRI_UPDATED=true
                ok "Niri: Super+E opens Thunar"
            else
                warn "Thunar is installed, but the Niri config was left unchanged."
            fi
        fi
        if [[ -f "$MANGO_CFG" ]]; then
            if command -v mango >/dev/null && as_target_writer write_mango_thunar_config "$MANGO_CFG"; then
                MANGO_UPDATED=true
                ok "Mango: Super+E opens Thunar"
            else
                warn "Thunar is installed, but the Mango config was left unchanged."
            fi
        fi
        if [[ ! -f "$CFG" && ! -f "$MANGO_CFG" ]]; then
            ok "No Niri or Mango config found. Thunar is available from the app launcher."
        fi
    fi
}
configure_thunar_shortcuts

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

if [[ "$NIRI_UPDATED" == true || "$MANGO_UPDATED" == true ]]; then
    printf '%s\n' 'Log out and back in for the Thunar startup command to take effect.'
fi

cat <<EOF

Done. Thunar is installed. Open it from your app launcher or run thunar.

SMB network shares:
  In Thunar press Ctrl+L and enter:  smb://servername/share
  Requires gvfs-smb, avahi-daemon and /etc/samba/smb.conf (all set up above).

If you prefer a much smaller install, the essential Thunar-only set is:
  sudo pacman -S --needed thunar gvfs thunar-volman
EOF
