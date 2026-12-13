#!/usr/bin/env bash
# Shared by the privileged setup entry points. Source only from the checkout.

as_target() {
    runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" LC_ALL=C "$@"
}

# Run only the named config writer and the publish helper as the desktop user.
as_target_writer() {
    local fn="$1"
    shift
    {
        printf '%s\n' 'set -euo pipefail'
        declare -f publish_user_config "$fn"
        printf '%s "$@"\n' "$fn"
    } | as_target bash -s -- "$@"
}

# Candidate files are in the same directory as the destination, so rename is
# atomic and validators can resolve relative includes. Run this as the user.
publish_user_config() {
    local candidate="$1" dest="$2" mode="$3" backup
    chmod "$mode" "$candidate"
    if [[ -L "$dest" || ( -e "$dest" && ! -f "$dest" ) ]]; then
        printf 'Refusing to replace non-regular config: %s\n' "$dest" >&2
        return 1
    fi
    if [[ -f "$dest" ]]; then
        backup="$(mktemp -- "${dest}.bak.$(date +%Y%m%d%H%M%S).XXXXXX")"
        cp -p -- "$dest" "$backup"
        printf 'Backed up %s to %s\n' "$dest" "$backup"
    fi
    mv -fT -- "$candidate" "$dest"
}

ly_enablement() {
    systemctl is-enabled "$1" 2>/dev/null || true
}

# This is deliberately a next-boot switch: don't stop a current login session.
# Record each attempted change, including failed commands that partly succeed.
switch_to_ly() {
    local enabled active current occupied unit state tty_num dm alias_id
    local -a seen=() changes=() before=() flags=() managers=(lightdm.service sddm.service gdm.service lxdm.service xdm.service slim.service greetd.service)
    local id list_rc failed=false rollback_failed=false
    local -A listed=() seen_manager=()

    # Enumerate without a pattern: no Ly instances is a valid fresh-install
    # state. Filter below so a wildcard no-match status cannot mask a failure.
    list_rc=0
    enabled="$(systemctl list-unit-files --no-legend --no-pager --type=service)" || list_rc=$?
    if (( list_rc != 0 )); then
        printf 'Failed to query systemd service unit files (exit %d).\n' "$list_rc" >&2
        return 1
    fi
    list_rc=0
    active="$(systemctl list-units --no-legend --no-pager --plain --type=service --state=active)" || list_rc=$?
    if (( list_rc != 0 )); then
        printf 'Failed to query active systemd services (exit %d).\n' "$list_rc" >&2
        return 1
    fi
    while read -r unit state _; do
        if [[ "$unit" =~ ^ly@tty[0-9]+\.service$ && ( "$state" == enabled || "$state" == enabled-runtime ) ]]; then
            listed["$unit"]=1
        fi
    done <<< "$enabled"
    while read -r unit _; do
        if [[ "$unit" =~ ^ly@tty[0-9]+\.service$ ]]; then
            listed["$unit"]=1
        fi
    done <<< "$active"
    seen=("${!listed[@]}")
    if (( ${#seen[@]} > 1 )); then
        printf 'More than one Ly instance is enabled or active (%s). Resolve that before switching.\n' "${seen[*]}" >&2
        return 1
    elif (( ${#seen[@]} == 1 )); then
        unit="${seen[0]}"
        tty_num="${unit#ly@tty}"
        tty_num="${tty_num%.service}"
    else
        current="$(tty 2>/dev/null || true)"
        occupied="$(who | awk '$2 ~ /^tty[0-9]+$/ {print $2}')" || return 1
        tty_num=""
        for id in 2 3 4 5 6; do
            if [[ "$current" != "/dev/tty$id" ]] && ! grep -qx "tty$id" <<< "$occupied"; then
                tty_num="$id"
                break
            fi
        done
        if [[ -z "$tty_num" ]]; then
            printf 'No free TTY found for Ly. Existing login services are unchanged.\n' >&2
            return 1
        fi
        unit="ly@tty$tty_num.service"
    fi

    alias_id="$(systemctl show --property=Id --value display-manager.service 2>/dev/null || true)"
    if [[ "$alias_id" == *.service && "$alias_id" != display-manager.service && "$alias_id" != ly@*.service ]]; then
        managers+=("$alias_id")
    fi
    managers+=("getty@tty$tty_num.service")

    state="$(ly_enablement "$unit")"
    if [[ "$state" != enabled ]]; then
        changes+=("$unit"); before+=("$state")
        if ! systemctl enable "$unit" || [[ "$(ly_enablement "$unit")" != enabled ]]; then
            failed=true
        fi
    fi

    if [[ "$failed" == false ]]; then
        for dm in "${managers[@]}"; do
            [[ ! ${seen_manager[$dm]+seen} ]] || continue
            seen_manager["$dm"]=1
            state="$(ly_enablement "$dm")"
            case "$state" in
                enabled|enabled-runtime)
                    changes+=("$dm"); before+=("$state")
                    if [[ "$state" == enabled-runtime ]]; then
                        flags=(--runtime)
                    else
                        flags=()
                    fi
                    if ! systemctl "${flags[@]}" disable "$dm" ||
                        [[ "$(ly_enablement "$dm")" =~ ^enabled(-runtime)?$ ]]; then
                        failed=true
                        break
                    fi
                    ;;
            esac
        done
    fi

    if [[ "$failed" == true ]]; then
        for (( id=${#changes[@]}-1; id>=0; id-- )); do
            dm="${changes[id]}"
            case "${before[id]}" in
                enabled)
                    systemctl enable "$dm" || rollback_failed=true
                    ;;
                enabled-runtime)
                    if [[ "$dm" == "$unit" ]]; then
                        systemctl disable "$dm" || rollback_failed=true
                    fi
                    systemctl --runtime enable "$dm" || rollback_failed=true
                    ;;
                *)
                    if [[ "$(ly_enablement "$dm")" =~ ^enabled(-runtime)?$ ]]; then
                        systemctl disable "$dm" || rollback_failed=true
                    fi
                    ;;
            esac
            state="$(ly_enablement "$dm")"
            case "${before[id]}" in
                enabled|enabled-runtime)
                    [[ "$state" == "${before[id]}" ]] || rollback_failed=true
                    ;;
                *)
                    [[ ! "$state" =~ ^enabled(-runtime)?$ ]] || rollback_failed=true
                    ;;
            esac
        done
        if [[ "$rollback_failed" == true ]]; then
            printf 'Ly switch failed and rollback was incomplete. Check login services before rebooting.\n' >&2
        else
            printf 'Ly switch failed. The previous login enablement was restored.\n' >&2
        fi
        return 1
    fi

    printf 'Ly is enabled on tty%s for the next boot. No running login service was stopped.\n' "$tty_num"
}

# The calling installer reads the resulting flag.
# shellcheck disable=SC2034
parse_desktop_flags() {
    ENABLE_LY=false
    while (( $# )); do
        case "$1" in
            --enable-ly) ENABLE_LY=true ;;
            -h|--help)
                printf 'Usage: sudo bash %s [--enable-ly]\n' "$0"
                printf 'By default, the current login services are left unchanged.\n'
                exit 0
                ;;
            *)
                printf 'Unknown option: %s (see --help)\n' "$1" >&2
                exit 2
                ;;
        esac
        shift
    done
}
