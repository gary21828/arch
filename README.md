# Arch Linux manual desktop setup scripts

**Ly + Noctalia desktops with Niri, MangoWM, Labwc, or Umbriel, plus Luciole and Thunar file managers**

These are step-by-step setup scripts for building a Wayland desktop from a minimal Arch Linux install. Most scripts use **official Arch repositories only** (`core`/`extra`). The Umbriel script installs `yay` and pulls `umbriel-git` + `luciole-git` from the AUR. The Luciole script builds the file manager from source.

Each script prints numbered steps with `[OK]` / `[FAIL]` checks, so you can verify each stage before moving on.

---

## The scripts

| Script | Purpose | Run |
|---|---|---|
| `setup-niri-noctalia.sh` | Ly + **Niri** + Noctalia | `sudo bash setup-niri-noctalia.sh` |
| `setup-mango-noctalia.sh` | Ly + **MangoWM** + Noctalia | `sudo bash setup-mango-noctalia.sh` |
| `setup-labwc-noctalia.sh` | Ly + **Labwc** + Noctalia | `sudo bash setup-labwc-noctalia.sh` |
| `setup-umbriel-noctalia.sh` | Ly + **Umbriel** + Luciole + Noctalia (AUR via yay) | `sudo bash setup-umbriel-noctalia.sh` |
| `setup-luciole.sh` | Build/install **Luciole** from source + removable-media support | `sudo bash setup-luciole.sh` |
| `setup-thunar.sh` | Install **Thunar** with helpers, Samba/USB/thumbnail support, and keybinds | `sudo bash setup-thunar.sh` |
| `thunar-theme` | Toggle Thunar (GTK3) between dark and light theme | `./thunar-theme [dark\|light\|toggle\|status]` |

---

## Prerequisites

- Minimal Arch Linux install with `pacman`, `systemd`, `sudo` and network access
- `[extra]` enabled in `/etc/pacman.conf`
- A normal user with a home directory and sudo rights (scripts detect the user via `SUDO_USER`)
- Clone or download the entire checkout (the installers use `lib/desktop-setup.sh`), then run from a terminal with `sudo bash <script>`

The setup scripts back up config files before editing them (`.bak` or `.bak.<timestamp>`). They also warn if they have to fall back from `$SUDO_USER` to the first normal user.

---

## Recommended order

1. **Choose a compositor** and run one of:
   - `setup-niri-noctalia.sh`
   - `setup-mango-noctalia.sh`
   - `setup-labwc-noctalia.sh`
   - `setup-umbriel-noctalia.sh` (includes Luciole via AUR)
2. Select the session in your existing display manager, or start it from a TTY. To set up Ly for the next boot, pass `--enable-ly` when running the compositor installer.
3. **Add a file manager** if you didn't use the Umbriel script:
   - `setup-luciole.sh` (source build), or
   - `setup-thunar.sh`
4. Optionally use `thunar-theme` to switch Thunar between dark and light.

> Thunar works with all four sessions. Only Niri and Mango config files are eligible for the optional shortcut edits; use `--no-keybinds` to skip all edits.

---

## What each script does

### Compositor scripts

**`setup-niri-noctalia.sh`**  
Niri + Noctalia, with the GNOME screen-sharing portal and a PipeWire audio stack. Stages and validates `~/.config/niri/config.kdl` before installing it.

**`setup-mango-noctalia.sh`**  
MangoWM + Noctalia with a PipeWire audio stack. Stages and validates `~/.config/mango/config.conf` before installing it.

**`setup-labwc-noctalia.sh`**  
Labwc + Noctalia (official repos only). Checks XML and autostart shell syntax before installing those files.

**`setup-umbriel-noctalia.sh`**  
Umbriel + Luciole + Noctalia. Installs `yay` if missing, then `umbriel-git` and `luciole-git` from the AUR. Writes a full `~/.config/umbriel/config.toml` (appearance, blur, window/layer rules, media keys) and validates it with `umbriel config validate`.

### File manager scripts

**`setup-luciole.sh`**  
Clones and builds Luciole from source into `/usr/local`. Adds Super+E bind for Niri and MangoWM. Installs GVfs/udisks2 for removable media.

**`setup-thunar.sh`**  
Installs Thunar, Samba/USB/thumbnail helpers, and optional Super+E shortcuts for installed Niri and Mango sessions. With Labwc or Umbriel alone, it installs without editing shortcuts. Use `sudo bash setup-thunar.sh --no-keybinds` to leave all compositor configs alone. GVfs user services are started only when a session bus is present.

**`thunar-theme`**  
Toggles Thunar between dark and light by writing `~/.config/gtk-3.0/settings.ini` (`gtk-application-prefer-dark-theme`) and restarting the Thunar daemon. Also updates GNOME color-scheme via `gsettings` when available. Supports `dark`, `light`, `toggle` (default), and `status`.

---

## Verification commands

```bash
# Compositor configs
niri validate -c ~/.config/niri/config.kdl
mango -c ~/.config/mango/config.conf -p
xmllint --noout ~/.config/labwc/rc.xml
umbriel config validate -c ~/.config/umbriel/config.toml

# Desktop shell
noctalia msg status

# Display manager (after opting in to Ly)
systemctl list-unit-files 'ly@tty*.service'

# File managers
luciole --version
thunar --version
./thunar-theme status

# Logs
tail -f ~/.cache/noctalia/noctalia.log
```

---

## Switching sessions

All installed compositor sessions remain available. Log out and pick another
session in your display manager. The installers leave login services unchanged
unless you pass `--enable-ly`:

```bash
sudo bash setup-niri-noctalia.sh --enable-ly   # or the Mango, Labwc, or Umbriel installer
```

This reuses a single existing enabled/active Ly instance, or selects an unused
TTY. It enables Ly before disabling competing login services and attempts to
restore their previous enablement if a change fails. It never stops a running
login service or reboots the machine. Keep a recovery TTY available. If more
than one Ly instance is active or enabled, choose one before retrying.

To undo Ly, run these from another TTY or SSH, not from the Ly session you are stopping:

```bash
sudo systemctl disable --now ly@ttyX.service
sudo systemctl enable --now getty@ttyX.service
```

Replace `ttyX` with Ly’s TTY (`systemctl list-units 'ly@tty*.service'`). To restore a previous graphical login, re-enable its service as well.

---

## Tests

Run `bash tests/run.sh` for non-root regression checks. Login service commands
and compositor validators are stubbed; these checks do not boot a desktop.

## Notes and limitations

- Re-running a compositor installer regenerates its managed config. It does so as the desktop user and checks the candidate before replacing the live file. Successful replacements back up older files to `.bak.<timestamp>.*`; edits are not merged.
- Thunar’s optional Niri/Mango changes validate a candidate before replacing each file. Labwc and Umbriel shortcuts are not modified.
- Luciole from `setup-luciole.sh` is installed under `/usr/local` (pacman does not track it). The Umbriel script warns if `/usr/local/bin/luciole` shadows the AUR package.
- User-level GVfs services are only started when a session bus is present. Re-run file-manager scripts after login if needed.
- Umbriel is still young; configuration keys and behavior may change between updates. Check https://docs.noctalia.dev/umbriel/ if something looks different.
- Benign Noctalia log warnings (fprintd, BlueZ, upower, NetworkManager/iwd, weather DNS) are expected on a minimal system.
- Setup scripts require root via `sudo`. `thunar-theme` runs as the normal user.
