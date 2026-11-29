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
# 1. Install the essential packages
# ---------------------------------------------------------------------------
step 1 "Install packages (official repos only)"
# meson pulls in ninja and python3, but NOT pkgconf -- install it explicitly
# or dependency lookups such as wayland-protocols will fail.
# No base-devel group and no `just` are needed for a Meson build.
# gvfs provides the volume monitor Luciole uses to list USB sticks; udisks2
# performs the mounts; dosfstools covers the common FAT/FAT32 stick format.
pacman -S --needed --noconfirm \
    gcc meson pkgconf wayland-protocols nlohmann-json stb \
    gvfs udisks2 dosfstools
ok "Packages installed"

# Optional filesystems often found on USB sticks -- left out to stay minimal.
# Add them if you use exFAT or NTFS media:
#   sudo pacman -S --needed exfatprogs ntfs-3g
# Other optional helpers (left out to stay minimal):
#   gvfs-smb gvfs-dnssd  -> network shares / discovery
#   ffmpeg ffmpegthumbnailer poppler 7zip xdg-terminal-exec -> richer previews

# ---------------------------------------------------------------------------
# 2. Start removable-media services
# ---------------------------------------------------------------------------
step 2 "Enable udisks2 and the GVfs volume monitor"
systemctl enable --now udisks2.service
ok "udisks2.service is $(systemctl is-active udisks2.service)"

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
# 3. Build Luciole from source
# ---------------------------------------------------------------------------
step 3 "Clone and build Luciole (prefix /usr/local)"
SRC="$TARGET_HOME/luciole-src"
BUILD="$SRC/build-release"

runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" SRC="$SRC" BUILD="$BUILD" bash -s <<'EOS'
set -euo pipefail

# Meson uses the current directory as the source dir when only a build dir is
# given, so we must be inside the checkout before configuring.
cd "$SRC"

if [[ -d "$SRC/.git" ]]; then
    echo "    Updating existing checkout..."
    git -C "$SRC" pull --ff-only
else
    echo "    Cloning https://github.com/noctalia-dev/luciole.git ..."
    git clone https://github.com/noctalia-dev/luciole.git "$SRC"
fi

# Use plain Meson; `just` is only a development convenience wrapper.
# A failed earlier setup can leave an empty build dir -- start fresh in that case.
if [[ -f "$BUILD/build.ninja" ]]; then
    echo "    Reconfiguring existing build tree..."
    meson setup --reconfigure "$BUILD" \
        --buildtype=release --prefix=/usr/local -Dtests=disabled
else
    [[ ! -d "$BUILD" ]] || rm -rf "$BUILD"
    echo "    Configuring fresh build tree..."
    meson setup "$BUILD" \
        --buildtype=release --prefix=/usr/local -Dtests=disabled
fi
meson compile -C "$BUILD"
EOS
ok "Build finished"

# ---------------------------------------------------------------------------
# 4. Install it
# ---------------------------------------------------------------------------
step 4 "Install Luciole to /usr/local"
meson install -C "$BUILD"
ldconfig
ok "Installed"

# ---------------------------------------------------------------------------
# 5. Add a Super+E keybind (only once)
# ---------------------------------------------------------------------------
step 5 "Add Super+E keybind to niri"
CFG="$TARGET_HOME/.config/niri/config.kdl"
if [[ ! -f "$CFG" ]]; then
    warn "$CFG not found -- skipping keybind"
else
    if grep -q 'spawn "luciole"' "$CFG"; then
        ok "Keybind already present"
    else
        SNIPPET="$(mktemp)"
        printf '    Mod+E hotkey-overlay-title="Open File Manager: luciole" { spawn "luciole"; }\n' > "$SNIPPET"
        sed -i '/^binds {$/r '"$SNIPPET" "$CFG"
        rm -f "$SNIPPET"
        chown "$TARGET_USER:$TARGET_GROUP" "$CFG"
        ok "Keybind added"
    fi
    if runuser -u "$TARGET_USER" -- niri validate -c "$CFG" >/dev/null 2>&1; then
        ok "niri config still valid"
    else
        warn "niri validate failed -- run it manually to inspect"
    fi
fi

# ---------------------------------------------------------------------------
# 6. Verify
# ---------------------------------------------------------------------------
step 6 "Verification"
command -v luciole | sed 's/^/    luciole binary : /'
runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" luciole --version 2>/dev/null \
    | sed 's/^/    version        : /' || true
[[ -f /usr/local/share/applications/dev.noctalia.luciole.desktop ]] \
    && ok "Desktop entry installed (Noctalia launcher will find it)"
[[ -f /usr/local/share/luciole/assets/fonts/noctalia-tabler.ttf ]] \
    && ok "Runtime assets installed"
command -v udisksctl | sed 's/^/    udisksctl      : /'
echo "    Block devices:"
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT,TRAN 2>/dev/null | sed 's/^/      /' | head -20
echo "    udisks2 view:"
runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="$RUNTIME_DIR" \
    DBUS_SESSION_BUS_ADDRESS="$BUS" HOME="$TARGET_HOME" \
    udisksctl status 2>&1 | sed 's/^/      /' | head -15

cat <<EOF

\033[1;32mDone.\033[0m

- Luciole is installed to /usr/local/bin/luciole
- Press Super+E in niri, or find "Luciole" in the Noctalia launcher.
- USB sticks and Trash work through gvfs + udisks2.

IMPORTANT: if Luciole was already running, close and reopen it (or log out
and back in). GIO caches the volume monitor at startup, so a running Luciole
will not see the new GVfs backend until it is restarted.

If a mount is denied with "Not Authorized", enable Noctalia's polkit agent:
  Settings -> Security -> Authentication -> Polkit Agent

Manual test from a terminal in the graphical session:
  udisksctl mount -b /dev/sdb1
  udisksctl unmount -b /dev/sdb1

To update Luciole later:
  cd ~/luciole-src
  git pull --ff-only
  meson setup --reconfigure build-release --buildtype=release --prefix=/usr/local -Dtests=disabled
  meson compile -C build-release
  sudo meson install -C build-release
EOF
