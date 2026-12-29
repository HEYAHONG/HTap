#!/bin/sh
# htap.sh - Manage persistent Linux TAP interfaces named htap0, htap1, ...
# Usage: htap.sh add [N] | del NAME | list | help

set -eu

IP_CMD=

write_error() {
    printf '[htap] ERROR: %s\n' "$*" >&2
}

die() {
    write_error "$*"
    exit 1
}

show_usage() {
    cat <<'EOF'
Usage:
  htap.sh add [N]     Add a TAP adapter as htapN. With no N, use the first free index.
  htap.sh del NAME    Delete htapN. NAME can be named htapN or just the index N.
  htap.sh list        List all TAP adapters and their interface indexes.
  htap.sh help        Show this help.

Adding and deleting require root privileges.
EOF
}

lowercase() {
    printf '%s' "$1" | tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz'
}

is_htap_name() {
    case "$1" in
        htap*) digits=${1#htap} ;;
        *) return 1 ;;
    esac
    [ -n "$digits" ] || return 1
    case "$digits" in
        *[!0-9]*) return 1 ;;
    esac
    if [ "${#digits}" -gt 1 ]; then
        case "$digits" in
            0*) return 1 ;;
        esac
    fi
    return 0
}

normalize_name() {
    lowered=$(lowercase "$1")
    case "$lowered" in
        htap*) digits=${lowered#htap} ;;
        *) digits=$lowered ;;
    esac
    [ -n "$digits" ] || return 1
    case "$digits" in
        *[!0-9]*) return 1 ;;
    esac
    if [ "${#digits}" -gt 1 ]; then
        case "$digits" in
            0*) return 1 ;;
        esac
    fi
    name="htap$digits"
    if [ "${#name}" -gt 15 ]; then
        return 1
    fi
    printf '%s\n' "$name"
}

ensure_root() {
    if ! current_uid=$(id -u); then
        die "Could not determine the current user ID."
    fi
    if [ "$current_uid" -ne 0 ]; then
        die "Root privileges are required. Run this command with sudo."
    fi
}

ensure_ip() {
    if ! IP_CMD=$(command -v ip 2>/dev/null); then
        IP_CMD=
    fi
    if [ -z "$IP_CMD" ]; then
        die "The ip command (iproute2) was not found."
    fi
}

iface_exists() {
    if [ -d "/sys/class/net/$1" ]; then
        return 0
    fi
    "$IP_CMD" link show dev "$1" >/dev/null 2>&1
}

get_ifindex() {
    ifindex_value=
    if [ -r "/sys/class/net/$1/ifindex" ]; then
        read -r ifindex_value < "/sys/class/net/$1/ifindex" 2>/dev/null || ifindex_value=
    fi
    printf '%s\n' "$ifindex_value"
}

invoking_user() {
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        if id -u "$SUDO_USER" >/dev/null 2>&1; then
            printf '%s\n' "$SUDO_USER"
        fi
    fi
}

choose_name() {
    choose_index=0
    while :; do
        candidate="htap$choose_index"
        if [ "${#candidate}" -gt 15 ]; then
            return 1
        fi
        if ! iface_exists "$candidate"; then
            printf '%s\n' "$candidate"
            return 0
        fi
        choose_index=$((choose_index + 1))
    done
}

list_tap_names() {
    tap_output=
    if ! tap_output=$("$IP_CMD" tuntap list); then
        return 1
    fi
    printf '%s\n' "$tap_output" | while IFS= read -r tap_line; do
        [ -n "$tap_line" ] || continue
        tap_name=${tap_line%%: *}
        tap_rest=${tap_line#*: }
        case "$tap_rest" in
            tap|tap\ *) printf '%s\n' "$tap_name" ;;
        esac
    done
}

cmd_add() {
    if [ "$#" -gt 1 ]; then
        show_usage
        exit 1
    fi

    target=
    if [ "$#" -eq 1 ] && [ -n "$1" ]; then
        if ! target=$(normalize_name "$1"); then
            die "Invalid adapter name \"$1\". Use htapN or N, where N is 0 or a positive integer without leading zeros and has at most 11 digits."
        fi
    fi

    ensure_root
    ensure_ip

    if [ ! -c /dev/net/tun ]; then
        die "The TUN/TAP device /dev/net/tun was not found. Load the tun module or enable TUN/TAP."
    fi

    if [ -n "$target" ]; then
        if iface_exists "$target"; then
            die "Adapter name $target is already in use."
        fi
    else
        if ! target=$(choose_name); then
            die "No free htapN name was found."
        fi
    fi

    owner=$(invoking_user)
    if [ -n "$owner" ]; then
        if ! add_output=$("$IP_CMD" tuntap add dev "$target" mode tap user "$owner" 2>&1); then
            write_error "Failed to add TAP adapter $target."
            [ -z "$add_output" ] || printf '%s\n' "$add_output" >&2
            exit 1
        fi
    else
        if ! add_output=$("$IP_CMD" tuntap add dev "$target" mode tap 2>&1); then
            write_error "Failed to add TAP adapter $target."
            [ -z "$add_output" ] || printf '%s\n' "$add_output" >&2
            exit 1
        fi
    fi

    if ! iface_exists "$target"; then
        die "The adapter was created but its interface was not found."
    fi

    ifindex=$(get_ifindex "$target")
    if [ -n "$ifindex" ]; then
        printf '[htap] Added TAP adapter: %s (ifindex %s)\n' "$target" "$ifindex"
    else
        printf '[htap] Added TAP adapter: %s\n' "$target"
    fi
    exit 0
}

cmd_del() {
    if [ "$#" -ne 1 ]; then
        show_usage
        exit 1
    fi
    raw_target=$1
    if [ -z "$raw_target" ]; then
        show_usage
        exit 1
    fi

    if ! target=$(normalize_name "$raw_target"); then
        die "Invalid adapter name \"$raw_target\". Use htapN or N, where N is 0 or a positive integer without leading zeros and has at most 11 digits."
    fi

    ensure_root
    ensure_ip

    if ! taps=$(list_tap_names); then
        die "Failed to enumerate TAP adapters."
    fi

    found=0
    while IFS= read -r tap; do
        [ -n "$tap" ] || continue
        if [ "$tap" = "$target" ]; then
            found=1
            break
        fi
    done <<EOF
$taps
EOF

    if [ "$found" -ne 1 ]; then
        die "TAP adapter $target was not found."
    fi

    ifindex=$(get_ifindex "$target")
    if ! remove_output=$("$IP_CMD" link delete dev "$target" 2>&1); then
        write_error "Failed to delete TAP adapter $target."
        [ -z "$remove_output" ] || printf '%s\n' "$remove_output" >&2
        exit 1
    fi

    if iface_exists "$target"; then
        die "TAP adapter $target is still present after removal."
    fi

    if [ -n "$ifindex" ]; then
        printf '[htap] Deleted TAP adapter: %s (ifindex %s)\n' "$target" "$ifindex"
    else
        printf '[htap] Deleted TAP adapter: %s\n' "$target"
    fi
    exit 0
}

cmd_list() {
    if [ "$#" -gt 1 ]; then
        show_usage
        exit 1
    fi
    if [ "$#" -eq 1 ] && [ -n "$1" ]; then
        show_usage
        exit 1
    fi

    ensure_ip

    if ! taps=$(list_tap_names); then
        die "Failed to enumerate TAP adapters."
    fi

    printf 'NAME\tIFINDEX\n'
    count=0
    while IFS= read -r tap; do
        [ -n "$tap" ] || continue
        if is_htap_name "$tap"; then
            display_name=$tap
        else
            display_name=$(printf '"%s"' "$tap")
        fi
        ifindex=$(get_ifindex "$tap")
        if [ -z "$ifindex" ]; then
            ifindex='?'
        fi
        printf '%s\t%s\n' "$display_name" "$ifindex"
        count=$((count + 1))
    done <<EOF
$taps
EOF

    if [ "$count" -eq 0 ]; then
        printf '[htap] No TAP adapters found.\n'
    fi
    exit 0
}

if [ "$#" -eq 0 ]; then
    show_usage
    exit 1
fi

command_name=$(lowercase "$1")
shift

if [ "$command_name" = "help" ] || [ "$command_name" = "--help" ] || [ "$command_name" = "-h" ] || [ "$command_name" = "/?" ]; then
    show_usage
    exit 0
fi

case "$command_name" in
    add)
        cmd_add "$@"
        ;;
    del|delete|remove)
        cmd_del "$@"
        ;;
    list)
        cmd_list "$@"
        ;;
    *)
        show_usage
        exit 1
        ;;
esac
