#!/usr/bin/env bash
set -euo pipefail

# --- Normalization & Privilege Helpers ---

normalize_uuid() {
    local input_uuid="${1:-}"
    printf '%s' "$input_uuid" | tr -d '{}' | tr '[:upper:]' '[:lower:]'
}

normalize_style() {
    local raw_style="${1:-AUTO}"
    printf '%s' "$raw_style" | tr '[:lower:]' '[:upper:]'
}

normalize_mode() {
    local raw_mode="${1:-dev}"
    printf '%s' "$raw_mode" | tr '[:upper:]' '[:lower:]'
}

invoke_blkid() {
    if ! command -v blkid >/dev/null 2>&1; then
        return 0
    fi

    if [ "$(id -u)" -eq 0 ]; then
        blkid "$@" 2>/dev/null || true
    elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        sudo -n blkid "$@" 2>/dev/null || true
    else
        blkid "$@" 2>/dev/null || true
    fi
}

# --- Device Resolution Functions ---

resolve_mbr_device() {
    local target_part_num="$1"
    local line=""
    local name=""
    local dev_type=""
    local partn=""

    [ -n "$target_part_num" ] || return 1
    command -v lsblk >/dev/null 2>&1 || return 1

    while IFS= read -r line; do
        set -- $line
        name="${1:-}"
        dev_type="${2:-}"
        partn="${3:-}"
        if [ "$dev_type" = "part" ] && [ "$partn" = "$target_part_num" ] && [ -n "$name" ] && [ -b "/dev/$name" ]; then
            printf '/dev/%s\n' "$name"
            return 0
        fi
    done < <(lsblk -rno NAME,TYPE,PARTN 2>/dev/null || true)

    return 1
}

resolve_gpt_device() {
    local norm_uuid="$1"
    local part_num="$2"
    local dev=""
    local cand=""
    local info=""

    if [ -n "$norm_uuid" ]; then
        dev="$(invoke_blkid -t "PARTUUID=${norm_uuid}" -o device | head -n 1)"
        if [ -n "$dev" ] && [ -b "$dev" ]; then
            printf '%s\n' "$dev"
            return 0
        fi

        dev="$(invoke_blkid -t "UUID=${norm_uuid}" -o device | head -n 1)"
        if [ -n "$dev" ] && [ -b "$dev" ]; then
            printf '%s\n' "$dev"
            return 0
        fi

        for cand in /dev/sd*[0-9] /dev/nvme*n*p* /dev/vd*[0-9] /dev/loop*[0-9]; do
            [ -b "$cand" ] || continue
            info="$(invoke_blkid -p -o export "$cand")"
            if printf '%s\n' "$info" | grep -qiE "^(PARTUUID|UUID)=${norm_uuid}$"; then
                printf '%s\n' "$cand"
                return 0
            fi
        done
    fi

    [ -n "$part_num" ] && resolve_mbr_device "$part_num"
}

resolve_block_device() {
    local part_num="$1"
    local style="$2"
    local norm_uuid="$3"

    case "$style" in
        GPT)
            resolve_gpt_device "$norm_uuid" "$part_num"
            ;;
        MBR)
            resolve_mbr_device "$part_num"
            ;;
        AUTO|"")
            if [ -n "$norm_uuid" ]; then
                resolve_gpt_device "$norm_uuid" "$part_num" || resolve_mbr_device "$part_num"
            else
                resolve_mbr_device "$part_num"
            fi
            ;;
        *)
            echo "[ERROR] Unsupported partition style '$style' (expected GPT, MBR, or AUTO)." >&2
            return 2
            ;;
    esac
}

# --- Filesystem Probe Function ---

probe_fstype_for_device() {
    local dev_path="${1:-}"
    local fs_type=""

    [ -n "$dev_path" ] && [ -b "$dev_path" ] || return 1

    fs_type="$(invoke_blkid -p -s TYPE -o value "$dev_path" | head -n 1)"

    if [ -z "$fs_type" ] && command -v lsblk >/dev/null 2>&1; then
        fs_type="$(lsblk -ndo FSTYPE "$dev_path" 2>/dev/null | head -n 1 || true)"
    fi

    [ -n "$fs_type" ] || return 1
    printf '%s\n' "$fs_type" | tr '[:upper:]' '[:lower:]'
}

# --- Validation & Diagnostics ---

print_usage() {
    echo "Usage: $0 <part_num> <win_disk_num> <GPT|MBR|AUTO> [uuid] [dev|fstype]" >&2
}

validate_inputs() {
    local part_num="$1"
    local mode="$2"

    if [ -z "$part_num" ]; then
        print_usage
        return 2
    fi

    case "$mode" in
        dev|fstype) return 0 ;;
        *)
            echo "[ERROR] Unsupported mode '$mode' (expected 'dev' or 'fstype')." >&2
            print_usage
            return 2
            ;;
    esac
}

report_failure() {
    local mode="$1"
    local part_num="$2"
    local win_disk_num="$3"
    local style="$4"
    local raw_uuid="$5"
    local resolved_dev="${6:-}"

    {
        echo "[ERROR] Failed '$mode' lookup (part_num='${part_num:-<none>}', win_disk_num='${win_disk_num:-<none>}', style='$style', uuid='${raw_uuid:-<empty>}', dev='${resolved_dev:-<none>}')."
        echo "[CHECK] 1) Confirm disk is bare-mounted into WSL2 (probe one bare disk at a time)."
        echo "[CHECK] 2) For GPT, verify uuid (PARTUUID/UUID); for MBR, verify part_num (PARTN)."
        echo "[CHECK] 3) Ensure blkid/lsblk have permissions (root or passwordless sudo) and filesystem is formatted/healthy."
    } >&2
}

# --- Entrypoint ---

main() {
    local part_num="${1:-}"
    local win_disk_num="${2:-}"
    local raw_style="${3:-AUTO}"
    local raw_uuid="${4:-}"
    local raw_mode="${5:-dev}"

    local style=""
    local norm_uuid=""
    local mode=""
    local dev_path=""
    local fs_type=""

    style="$(normalize_style "$raw_style")"
    norm_uuid="$(normalize_uuid "$raw_uuid")"
    mode="$(normalize_mode "$raw_mode")"

    validate_inputs "$part_num" "$mode" || exit $?

    dev_path="$(resolve_block_device "$part_num" "$style" "$norm_uuid" || true)"
    if [ -z "$dev_path" ] || [ ! -b "$dev_path" ]; then
        report_failure "$mode" "$part_num" "$win_disk_num" "$style" "$raw_uuid" ""
        exit 1
    fi

    if [ "$mode" = "dev" ]; then
        printf '%s\n' "$dev_path"
        exit 0
    fi

    fs_type="$(probe_fstype_for_device "$dev_path" || true)"
    if [ -n "$fs_type" ]; then
        printf '%s\n' "$fs_type"
        exit 0
    fi

    report_failure "$mode" "$part_num" "$win_disk_num" "$style" "$raw_uuid" "$dev_path"
    exit 1
}

main "$@"