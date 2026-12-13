#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
# shellcheck source=lib/desktop-setup.sh
source lib/desktop-setup.sh

tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
export TARGET_HOME="$tmp/home" PATH="$tmp/bin:$PATH"
mkdir -p "$tmp/units" "$tmp/bin" "$TARGET_HOME/.config"/{niri,mango,labwc,umbriel}
die() { printf '%s\n' "$*" >&2; exit 1; }
ok() { printf '%s\n' "$*"; }
warn() { printf '%s\n' "$*"; }

# Service state is in scratch files; no system service commands are run.
systemctl() {
    local scope=enabled action unit f state
    if [[ "$1" == --runtime ]]; then scope="enabled-runtime"; shift; fi
    action="$1"; unit="${2:-}"
    case "$action" in
        list-unit-files)
            # No-match wildcard patterns fail on a real systemctl installation.
            # Regression checks must reject reintroducing these patterns.
            [[ " $* " != *'ly@tty*.service'* ]] || return 1
            [[ "${LIST_UNIT_FILES_RC:-0}" == 0 ]] || return "$LIST_UNIT_FILES_RC"
            for f in "$tmp/units"/*; do
                [[ -f "$f" ]] || continue
                printf '%s %s\n' "${f##*/}" "$(<"$f")"
            done
            ;;
        list-units)
            [[ " $* " != *'ly@tty*.service'* ]] || return 1
            [[ "${LIST_UNITS_RC:-0}" == 0 ]] || return "$LIST_UNITS_RC"
            printf '%s' "${ACTIVE_LY:-}"
            ;;
        show) printf '%s\n' "sddm.service" ;;
        is-enabled)
            state=disabled
            [[ ! -f "$tmp/units/$unit" ]] || state="$(<"$tmp/units/$unit")"
            printf '%s\n' "$state"
            [[ "$state" =~ ^enabled(-runtime)?$ ]]
            ;;
        enable)
            printf 'enable %s\n' "$unit" >> "$tmp/calls"
            printf '%s' "$scope" > "$tmp/units/$unit"
            [[ "$unit" != "${FAIL_ENABLE:-}" ]]
            ;;
        disable)
            printf 'disable %s\n' "$unit" >> "$tmp/calls"
            rm -f -- "$tmp/units/$unit"
            [[ "$unit" != "${FAIL_DISABLE:-}" ]]
            ;;
        *) die "Unexpected systemctl command: $*" ;;
    esac
}
tty() { printf '/dev/tty2\n'; }
who() { printf 'someone tty3 2000-01-01\n'; }
reset_units() {
    rm -f -- "$tmp"/units/*
    : > "$tmp/calls"
    printf enabled > "$tmp/units/sddm.service"
    unset ACTIVE_LY FAIL_ENABLE FAIL_DISABLE LIST_UNIT_FILES_RC LIST_UNITS_RC
}

reset_units
parse_desktop_flags
[[ "$ENABLE_LY" == false ]] || die "Ly not opt-in"
parse_desktop_flags --enable-ly
[[ "$ENABLE_LY" == true ]] || die "Cannot opt in to Ly"
switch_to_ly
diff -u <(printf 'enable ly@tty4.service\ndisable sddm.service\n') "$tmp/calls"

reset_units
printf enabled > "$tmp/units/ly@tty6.service"
switch_to_ly
diff -u <(printf 'disable sddm.service\n') "$tmp/calls"

# Fresh installations have no Ly instance yet; querying all services must
# succeed even when a wildcard-specific query would return exit status 1.
reset_units
LIST_UNIT_FILES_RC=1
if switch_to_ly > "$tmp/ly.stdout" 2> "$tmp/ly.stderr"; then
    die "Accepted a failed list-unit-files query"
fi
grep -q 'Failed to query systemd service unit files (exit 1).' "$tmp/ly.stderr" ||
    die "Did not diagnose a list-unit-files failure"
[[ ! -s "$tmp/calls" ]] || die "Changed services after a failed list-unit-files query"

reset_units
LIST_UNITS_RC=1
if switch_to_ly > "$tmp/ly.stdout" 2> "$tmp/ly.stderr"; then
    die "Accepted a failed list-units query"
fi
grep -q 'Failed to query active systemd services (exit 1).' "$tmp/ly.stderr" ||
    die "Did not diagnose a list-units failure"
[[ ! -s "$tmp/calls" ]] || die "Changed services after a failed list-units query"

reset_units
printf enabled > "$tmp/units/ly@tty5.service"
printf enabled > "$tmp/units/ly@tty6.service"
if switch_to_ly; then die "Accepted competing Ly instances"; fi
[[ ! -s "$tmp/calls" ]] || die "Changed services with competing Ly instances"

reset_units
FAIL_ENABLE=ly@tty4.service
if switch_to_ly; then die "Accepted a failed enable"; fi
[[ "$(ly_enablement sddm.service)" == enabled && "$(ly_enablement ly@tty4.service)" == disabled ]] ||
    die "Did not undo a partial Ly enable"

reset_units
printf enabled-runtime > "$tmp/units/getty@tty4.service"
FAIL_DISABLE=getty@tty4.service
if switch_to_ly; then die "Accepted a failed disable"; fi
[[ "$(ly_enablement sddm.service)" == enabled &&
    "$(ly_enablement getty@tty4.service)" == enabled-runtime &&
    "$(ly_enablement ly@tty4.service)" == disabled ]] ||
    die "Did not restore the existing login and TTY services"

# Run the real config functions with scratch fixtures and harmless validators.
as_target() { env HOME="$TARGET_HOME" "$@"; }
export VALIDATE_STATUS=0
for n in niri mango xmllint umbriel; do
    cat > "$tmp/bin/$n" <<'VALIDATOR'
#!/usr/bin/env bash
for f in "$@"; do
    if [[ -f "$f" ]]; then
        [[ "$f" == */.*-setup.* ]] || exit 95
        exit "$VALIDATE_STATUS"
    fi
done
exit 96
VALIDATOR
    chmod +x "$tmp/bin/$n"
done
mkdir -p "$tmp/defaults"
printf 'spawn-at-startup "waybar"\nbinds {\n  Mod+D { spawn "fuzzel"; }\n}\n' > "$tmp/defaults/niri"
printf 'layer_animations=1\n' > "$tmp/defaults/mango"

extract_writer() {
    awk -v f="$1" '$0 == f "() (" { on=1 } on { print } on && /^\)$/ { exit }' "$2"
}
for n in niri mango labwc umbriel; do
    f="write_${n}_config"
    extract_writer "$f" "setup-${n}-noctalia.sh" |
        sed -e "s|/usr/share/doc/niri/default-config.kdl|$tmp/defaults/niri|" \
            -e "s|/etc/mango/config.conf|$tmp/defaults/mango|" > "$tmp/$n.writer"
    # shellcheck disable=SC1090
    source "$tmp/$n.writer"
    case "$n" in
        niri) config=config.kdl ;;
        mango) config=config.conf ;;
        labwc) config=rc.xml; printf 'old autostart\n' > "$TARGET_HOME/.config/$n/autostart" ;;
        umbriel) config=config.toml ;;
    esac
    config="$TARGET_HOME/.config/$n/$config"
    printf 'previous\n' > "$config"
    export VALIDATE_STATUS=1
    if as_target_writer "$f" "$config"; then die "$n accepted an invalid config"; fi
    [[ "$(<"$config")" == previous ]] || die "$n overwrote the live config on failure"
    if [[ "$n" == labwc && "$(<"$TARGET_HOME/.config/labwc/autostart")" != 'old autostart' ]]; then
        die "Labwc replaced autostart on validation failure"
    fi
    if compgen -G "${config%/*}/.*-setup.*" >/dev/null; then die "$n leaked candidate files"; fi
    export VALIDATE_STATUS=0
    as_target_writer "$f" "$config"
    [[ "$(<"$config")" != previous ]] || die "$n failed to publish the candidate"
    backups=("$config".bak.*)
    [[ "$(<"${backups[0]}")" == previous ]] || die "$n did not preserve the backup"
done

CFG="$TARGET_HOME/.config/niri/config.kdl"
MANGO_CFG="$TARGET_HOME/.config/mango/config.conf"
NIRI_UPDATED=false MANGO_UPDATED=false SKIP_SHORTCUTS=false
awk '/^write_niri_thunar_config\(\)/ { on=1 } on && /^configure_thunar_shortcuts$/ { exit } on { print }' \
    setup-thunar.sh > "$tmp/thunar.writer"
# shellcheck disable=SC1091
source "$tmp/thunar.writer"
mv "$CFG" "$tmp/niri-original"
mv "$MANGO_CFG" "$tmp/mango-original"
configure_thunar_shortcuts
[[ "$NIRI_UPDATED" == false && "$MANGO_UPDATED" == false ]] || die "Thunar tried to configure another compositor"

mv "$tmp/niri-original" "$CFG"
mv "$tmp/mango-original" "$MANGO_CFG"
SKIP_SHORTCUTS=true
configure_thunar_shortcuts
if grep -q thunar "$CFG" "$MANGO_CFG"; then die "Thunar modified configs despite --no-keybinds"; fi

export SKIP_SHORTCUTS=false VALIDATE_STATUS=1
configure_thunar_shortcuts
if grep -q thunar "$CFG" "$MANGO_CFG"; then die "Thunar replaced a config after validation failure"; fi

export VALIDATE_STATUS=0
configure_thunar_shortcuts
cp "$CFG" "$tmp/niri-first"
cp "$MANGO_CFG" "$tmp/mango-first"
configure_thunar_shortcuts
cmp "$CFG" "$tmp/niri-first"
cmp "$MANGO_CFG" "$tmp/mango-first"
grep -q 'Mod+E { spawn "thunar"; }' "$CFG"
grep -q 'bind=SUPER,e,spawn,thunar' "$MANGO_CFG"

echo 'Arch installer regression checks passed.'
