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
- Run the setup scripts from a terminal with `sudo bash <script>`

The setup scripts back up config files before editing them (`.bak` or `.bak.<timestamp>`). They also warn if they have to fall back from `$SUDO_USER` to the first normal user.

---

## Recommended order

1. **Choose a compositor** and run one of:
   - `setup-niri-noctalia.sh`
   - `setup-mango-noctalia.sh`
   - `setup-labwc-noctalia.sh`
   - `setup-umbriel-noctalia.sh` (includes Luciole via AUR)
2. **Reboot**, select the session in ly, and log in.
3. **Add a file manager** if you didn't use the Umbriel script:
   - `setup-luciole.sh` (source build), or
   - `setup-thunar.sh`
4. Optionally use `thunar-theme` to switch Thunar between dark and light.

> The file-manager scripts add a Super+E bind for Niri and MangoWM. Labwc and Umbriel configs already include their own binds where applicable.

---

## What each script does

### Compositor scripts

**`setup-niri-noctalia.sh`**  
Ly + Niri + Noctalia. Writes `~/.config/niri/config.kdl` with Noctalia spawn-at-startup and keybinds.

**`setup-mango-noctalia.sh`**  
Ly + MangoWM + Noctalia. Writes `~/.config/mango/config.conf` with Noctalia integration.

**`setup-labwc-noctalia.sh`**  
Ly + Labwc + Noctalia (official repos only). Writes `~/.config/labwc/rc.xml` and `autostart`. Validates XML with `xmllint`.

**`setup-umbriel-noctalia.sh`**  
Ly + Umbriel + Luciole + Noctalia. Installs `yay` if missing, then `umbriel-git` and `luciole-git` from the AUR. Writes a full `~/.config/umbriel/config.toml` (appearance, blur, window/layer rules, media keys) and validates it with `umbriel config validate`.

### File manager scripts

**`setup-luciole.sh`**  
Clones and builds Luciole from source into `/usr/local`. Adds Super+E bind for Niri and MangoWM. Installs GVfs/udisks2 for removable media.

**`setup-thunar.sh`**  
Installs Thunar + helpers, Samba/USB/thumbnail support, and Super+E binds for Niri and MangoWM. Starts user GVfs services only when a session bus is present.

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

# Display manager
systemctl is-enabled ly@tty2.service

# File managers
luciole --version
thunar --version
./thunar-theme status

# Logs
tail -f ~/.cache/noctalia/noctalia.log
```

---

## Switching sessions

All installed compositor sessions remain available. Log out and pick another at the ly login screen. ly remembers your last choice.

To fully undo ly and return to a plain TTY:

```bash
sudo systemctl disable --now ly@ttyX.service
sudo systemctl enable --now getty@ttyX.service
sudo sed -i -E 's|^box_title = .*|box_title = "Manual"|' /etc/ly/config.ini
```

Replace `ttyX` with the TTY ly is using (`systemctl list-units 'ly@tty*.service'`).

---

## Notes and limitations

- Re-running a compositor script starts from the distro default config and re-applies the Noctalia changes. Manual edits outside those changes are preserved only in the `.bak.<timestamp>` backup. Integration blocks are idempotent.
- File-manager scripts add Super+E binds for Niri and MangoWM (idempotent). Labwc and Umbriel include their own binds in the configs written by their scripts.
- Luciole from `setup-luciole.sh` is installed under `/usr/local` (pacman does not track it). The Umbriel script warns if `/usr/local/bin/luciole` shadows the AUR package.
- User-level GVfs services are only started when a session bus is present. Re-run file-manager scripts after login if needed.
- Umbriel is still young; configuration keys and behavior may change between updates. Check https://docs.noctalia.dev/umbriel/ if something looks different.
- Benign Noctalia log warnings (fprintd, BlueZ, upower, NetworkManager/iwd, weather DNS) are expected on a minimal system.
- Setup scripts require root via `sudo`. `thunar-theme` runs as the normal user.
