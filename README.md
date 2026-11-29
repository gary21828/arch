# Arch Linux manual desktop setup scripts

**Niri / MangoWM with Noctalia, plus Luciole and Thunar file managers**

These are step-by-step setup scripts for building a Wayland desktop from a minimal Arch Linux install. They use **official Arch repositories only** (`core`/`extra`) — no AUR helper is required. The only source build is Luciole, which is cloned from GitHub and compiled with packages from the official repos.

Each script prints numbered steps with `[OK]` / `[FAIL]` checks, so you can verify each stage before moving on.

---

## The four scripts

| Script | Purpose | Run |
|---|---|---|
| `setup-niri-noctalia.sh` | Ly + **Niri** + Noctalia base desktop | `sudo bash ~/setup-niri-noctalia.sh` |
| `setup-mango-noctalia.sh` | Ly + **MangoWM** + Noctalia base desktop | `sudo bash ~/setup-mango-noctalia.sh` |
| `setup-luciole.sh` | Build/install **Luciole** (Noctalia's native Wayland file manager) + removable-media support | `sudo bash ~/setup-luciole.sh` |
| `setup-thunar.sh` | Install **Thunar** with full helpers, Samba/USB/thumbnail support, and niri integration | `sudo bash ~/setup-thunar.sh` |

---

## Prerequisites

- Minimal Arch Linux install with `pacman`, `systemd`, `sudo` and network access
- `[extra]` enabled in `/etc/pacman.conf` (all packages used are in `core`/`extra`)
- A normal user with a home directory and sudo rights (the scripts detect the user via `SUDO_USER`)
- Run the scripts from a terminal with `sudo bash <script>` — they will ask for your password

The scripts back up config files before editing them. Backups use `.bak` or `.bak.<timestamp>` suffixes. They also warn if they have to fall back from `$SUDO_USER` to the first normal user.

---

## Recommended order

1. **Choose a compositor** — run either `setup-niri-noctalia.sh` **or** `setup-mango-noctalia.sh`.
   Both install ly, Noctalia, XDG user folders, a terminal, portals, and your chosen WM.
   They do **not** remove the other compositor: ly will list both sessions.
2. **Reboot**, select your WM in ly, and log in.
3. **Add a file manager** — run either `setup-luciole.sh` or `setup-thunar.sh`.

> Note: the file-manager scripts edit the **niri** config for their `Super+E` bind. If you are using Mango, add the bind manually (see below).

---

## What each script does

### `setup-niri-noctalia.sh`

- Full `pacman -Syu` (with a clear warning before it runs) (with a clear warning before it runs)
- Installs `niri`, `noctalia`, `ly`, `xdg-user-dirs`, `alacritty`, portals, and Wayland utilities
- Creates the standard XDG folders (`~/Documents`, `~/Downloads`, etc.) and `~/.config/user-dirs.dirs`
- Writes `~/.config/niri/config.kdl` from niri's shipped default config:
  - `spawn-at-startup "noctalia"`
  - Noctalia keybinds and official integration window/layer rules
  - no fuzzel — `Mod+D` opens Noctalia's launcher/search
- Validates the config with `niri validate`
- Enables `ly@ttyX.service`, disables that TTY's getty, and sets the ly title to `Niri + Noctalia`

### `setup-mango-noctalia.sh`

- Same base setup, but installs `mangowm` instead of niri (includes the upgrade warning)
- Writes `~/.config/mango/config.conf` from `/etc/mango/config.conf`:
  - `exec_once=noctalia`
  - `layer_animations=0`
  - Noctalia IPC keybinds, media keys, alacritty bind
  - removes the dead default rofi/foot binds and the conflicting default `Alt+Tab` bind
- Validates the config with `mango -c ... -p`
- Enables ly and sets the ly title to `Mango + Noctalia`
- Reuses an already running/enabled ly instance instead of creating a second one
- Tested live: Mango + Noctalia session verified with `noctalia msg status` and `mmsg get keymode`

### `setup-luciole.sh`

- Installs the minimal Meson build toolchain plus `gvfs`, `udisks2` and `dosfstools`
- Starts the udisks2 daemon and the user-session GVfs volume monitor (USB sticks, Trash) when a session bus is available
- Clones/builds Luciole from `https://github.com/noctalia-dev/luciole` into `~/luciole-src` (shallow clone on first run)
- Installs to `/usr/local` (binary, desktop entry, icons, fonts, D-Bus/portal files)
- Adds `Mod+E { spawn "luciole"; }` to `~/.config/niri/config.kdl` (with backup and tolerant insertion) and validates it
- Verifies the binary, version, assets and `udisksctl status`

Updating Luciole later is manual; the exact commands are printed at the end of the script.

### `setup-thunar.sh`

- Installs the full package list from `setup-thunar.txt`:
  `thunar gvfs gvfs-mtp thunar-volman tumbler ffmpegthumbnailer thunar-archive-plugin xarchiver gvfs-smb avahi gnome-keyring seahorse cifs-utils`
- Creates `/etc/samba/smb.conf` if missing and loads the `cifs` kernel module
- Enables `avahi-daemon`, `udisks2`, and the user GVfs services (when a session bus is present)
- Adds `spawn-at-startup "thunar" "--daemon"` and `Mod+E { spawn "thunar"; }` to the niri config (replacing any previous Mod+E bind, with backup and tolerant insertion)
- Validates the niri config and verifies all services

This is the heaviest script: the package list adds roughly 85 packages on a minimal system, mainly from FFmpeg codecs and Samba client libraries. A lean alternative is noted in the script footer: `sudo pacman -S --needed thunar gvfs thunar-volman`.

---

## Keybinds

### Niri

| Key | Action |
|---|---|
| `Super+D` / `Super+Space` | Noctalia launcher / search |
| `Super+S` | Control center |
| `Super+,` | Noctalia settings |
| `Super+Return` | alacritty |
| `Alt+Tab` | Noctalia window switcher |
| `Mod+E` | Luciole or Thunar, whichever script you ran last |
| `Super+Q` | Close window |
| `Super+Shift+E` | Exit Niri |

### MangoWM

| Key | Action |
|---|---|
| `Super+D` / `Super+Space` | Noctalia launcher / search |
| `Super+S` | Control center |
| `Super+,` | Noctalia settings |
| `Super+Return` | alacritty |
| `Alt+Tab` | Noctalia window switcher |
| `Alt+Q` | Close window |
| `Super+M` | Quit Mango |

To bind a file manager in Mango, add one of these to `~/.config/mango/config.conf`:

```conf
bind=SUPER,e,spawn,luciole
# or
bind=SUPER,e,spawn,thunar
```

Then reload Mango's config (`Super+R`) or restart Mango.

---

## Verification commands

```bash
# Compositor configs
niri validate -c ~/.config/niri/config.kdl
mango -c ~/.config/mango/config.conf -p

# Desktop shell
noctalia msg status
mmsg get keymode

# Display manager
systemctl is-enabled ly@tty2.service

# File managers
luciole --version
thunar --version

# Logs
tail -f ~/.cache/noctalia/noctalia.log
tail -f ~/.local/state/ly-session.log
```

---

## Switching between Niri and Mango

Both sessions remain installed. Log out, and at the ly login screen select the session you want. ly remembers your last choice.

To fully undo ly and return to a plain TTY:

```bash
sudo systemctl disable --now ly@ttyX.service
sudo systemctl enable --now getty@ttyX.service
sudo sed -i -E 's|^box_title = .*|box_title = "Manual"|' /etc/ly/config.ini
```

Replace `ttyX` with the TTY ly is using (check with `systemctl list-units 'ly@tty*.service'`).

---

## Notes and limitations

- Re-running a compositor script (`setup-niri-noctalia.sh` or `setup-mango-noctalia.sh`) still starts from the distro default config and re-applies the Noctalia changes. Manual edits outside those changes are preserved only in the `.bak.<timestamp>` backup. The Noctalia integration blocks themselves are now idempotent (they are only added if their marker comments are missing).
- The file-manager scripts (`setup-luciole.sh` and `setup-thunar.sh`) only add a `Super+E` bind to the **niri** config. They skip the insertion cleanly if no `binds {` block is found, and they are idempotent for the keybind itself. Mango requires a manual bind as shown above.
- Luciole is installed under `/usr/local`, so pacman does not track it. Update it with the commands printed by `setup-luciole.sh`. The first clone is now shallow (`--depth 1`) for faster installs.
- `setup-thunar.sh` keeps the large package list from `setup-thunar.txt` intentionally; see its footer for the minimal variant.
- User-level GVfs services are only started when a session bus is present. If you run the file-manager scripts before logging into a graphical session, re-run them after login for full USB/Trash support.
- Benign Noctalia log warnings (fprintd, BlueZ, upower, NetworkManager/iwd, weather DNS) are expected on a minimal system and do not affect the desktop.
- All scripts require root via `sudo`; they will not work when run as a normal user without it.
