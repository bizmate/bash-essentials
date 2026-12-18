#!/usr/bin/env bash
#
# smartctl-check.sh - read-only SMART health checks for physical disks.
#
# Designed for on-demand checks on servers with disks already in service.
# The default checks do not start self-tests and do not write to the disks.
#
# See docs/SMARTCTL_CHECK.md for usage and interpretation.
#
set -u

SCRIPT_NAME="$(basename "$0")"
VERSION="1.0.0"

# Check selection (default: everything).
DO_HEALTH=1
DO_COUNTERS=1
DO_SELFTEST=1
DO_RAID=1
GROUP_SELECTED=0

# Thresholds.
TEMP_WARN=70
TEMP_CRIT=80
USED_WARN=80
USED_CRIT=90
SPARE_WARN=10

# Runtime options.
DEVICES=()
DEVICE_TYPE=""
LIST_ONLY=0
SELF_TEST=""
ABORT_TEST=0
NO_SPIN_UP=0
NO_COLOR_FLAG=0
QUIET=0

# Counters.
WARN_COUNT=0
CRIT_COUNT=0
DEVICE_COUNT=0

# Set by read_smart().
SMART_OUTPUT=""
SMART_RC=0

# Colours (populated by init_colors after argument parsing).
C_RESET=""
C_RED=""
C_YELLOW=""
C_GREEN=""
C_BLUE=""
C_BOLD=""

init_colors() {
    if [ -t 1 ] && [ "$NO_COLOR_FLAG" -eq 0 ] && [ -z "${NO_COLOR:-}" ]; then
        C_RESET=$'\033[0m'
        C_RED=$'\033[31m'
        C_YELLOW=$'\033[33m'
        C_GREEN=$'\033[32m'
        C_BLUE=$'\033[34m'
        C_BOLD=$'\033[1m'
    else
        C_RESET=""
        C_RED=""
        C_YELLOW=""
        C_GREEN=""
        C_BLUE=""
        C_BOLD=""
    fi
}

err() {
    printf '%sERROR:%s %s\n' "$C_RED" "$C_RESET" "$*" >&2
}

ok() {
    if [ "$QUIET" -eq 0 ]; then
        printf '  %s[ OK ]%s %s\n' "$C_GREEN" "$C_RESET" "$*"
    fi
}

info() {
    if [ "$QUIET" -eq 0 ]; then
        printf '  %s[INFO]%s %s\n' "$C_BLUE" "$C_RESET" "$*"
    fi
}

note() {
    if [ "$QUIET" -eq 0 ]; then
        printf '  %s[NOTE]%s %s\n' "$C_YELLOW" "$C_RESET" "$*"
    fi
}

warn() {
    WARN_COUNT=$((WARN_COUNT + 1))
    printf '  %s[WARN]%s %s\n' "$C_YELLOW" "$C_RESET" "$*"
}

crit() {
    CRIT_COUNT=$((CRIT_COUNT + 1))
    printf '  %s[CRIT]%s %s\n' "$C_RED" "$C_RESET" "$*"
}

usage() {
    cat <<'EOF'
Usage: smartctl-check.sh [OPTIONS] [DEVICE...]

Read-only SMART health checks for physical disks and Linux md RAID arrays.

Check selection (default: --all):
  -a, --all             Run all checks (default)
  -q, --quick           Health + critical counters + RAID (no self-test log)
      --health          Overall SMART health and SMART support only
      --counters        Critical counters (NVMe wear/errors, SATA attributes)
      --selftest        SMART self-test log only
      --raid            Linux md RAID arrays only
      --no-raid         Skip RAID checks
      --no-selftest     Skip self-test log checks

Devices:
  -d, --device DEV      Check DEV (repeatable; default: auto-discover)
      --device-type T   smartctl -d value, e.g. sat, nvme, megaraid,0
  -l, --list            List candidate disks and smartctl --scan output

Thresholds:
      --temp-warn N     Temperature warning threshold in C (default: 70)
      --temp-crit N     Temperature critical threshold in C (default: 80)
      --used-warn N     NVMe Percentage Used warning (default: 80)
      --used-crit N     NVMe Percentage Used critical (default: 90)
      --spare-warn N    NVMe Available Spare warning % (default: 10)

Self-tests (explicit; may affect I/O):
      --short-test      Start a short SMART self-test and exit
      --long-test       Start a long SMART self-test and exit
      --abort-test      Abort a running SMART self-test and exit

Other:
      --no-spin-up      Do not wake sleeping SATA disks (-n standby)
      --no-color        Disable coloured output
      --quiet           Only print warnings, criticals and the summary
  -h, --help            Show this help
      --version         Show version

Exit codes:
  0  all checks passed
  1  one or more warnings
  2  one or more critical findings
  3  usage or environment error

Examples:
  sudo bin/smartctl-check.sh
  sudo bin/smartctl-check.sh --quick
  sudo bin/smartctl-check.sh --device /dev/nvme0n1 --device /dev/nvme1n1
  sudo bin/smartctl-check.sh --device /dev/sda --device-type megaraid,0
  sudo bin/smartctl-check.sh --list
EOF
}

is_uint() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}

# --- Argument parsing -------------------------------------------------------
while [ "$#" -gt 0 ]; do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        --version)
            printf '%s %s\n' "$SCRIPT_NAME" "$VERSION"
            exit 0
            ;;
        -a|--all)
            DO_HEALTH=1
            DO_COUNTERS=1
            DO_SELFTEST=1
            DO_RAID=1
            GROUP_SELECTED=1
            ;;
        -q|--quick)
            DO_HEALTH=1
            DO_COUNTERS=1
            DO_SELFTEST=0
            DO_RAID=1
            GROUP_SELECTED=1
            ;;
        --health)
            if [ "$GROUP_SELECTED" -eq 0 ]; then
                DO_COUNTERS=0
                DO_SELFTEST=0
                DO_RAID=0
            fi
            DO_HEALTH=1
            GROUP_SELECTED=1
            ;;
        --counters)
            if [ "$GROUP_SELECTED" -eq 0 ]; then
                DO_HEALTH=0
                DO_SELFTEST=0
                DO_RAID=0
            fi
            DO_COUNTERS=1
            GROUP_SELECTED=1
            ;;
        --selftest)
            if [ "$GROUP_SELECTED" -eq 0 ]; then
                DO_HEALTH=0
                DO_COUNTERS=0
                DO_RAID=0
            fi
            DO_SELFTEST=1
            GROUP_SELECTED=1
            ;;
        --raid)
            if [ "$GROUP_SELECTED" -eq 0 ]; then
                DO_HEALTH=0
                DO_COUNTERS=0
                DO_SELFTEST=0
            fi
            DO_RAID=1
            GROUP_SELECTED=1
            ;;
        --no-raid)
            DO_RAID=0
            ;;
        --no-selftest)
            DO_SELFTEST=0
            ;;
        -d|--device)
            if [ "$#" -lt 2 ]; then
                err "option $1 requires a value"
                exit 3
            fi
            DEVICES+=("$2")
            shift
            ;;
        --device=*)
            DEVICES+=("${1#*=}")
            ;;
        --device-type)
            if [ "$#" -lt 2 ]; then
                err "option $1 requires a value"
                exit 3
            fi
            DEVICE_TYPE="$2"
            shift
            ;;
        --device-type=*)
            DEVICE_TYPE="${1#*=}"
            ;;
        -l|--list)
            LIST_ONLY=1
            ;;
        --temp-warn)
            if [ "$#" -lt 2 ]; then
                err "option $1 requires a value"
                exit 3
            fi
            TEMP_WARN="$2"
            shift
            ;;
        --temp-warn=*)
            TEMP_WARN="${1#*=}"
            ;;
        --temp-crit)
            if [ "$#" -lt 2 ]; then
                err "option $1 requires a value"
                exit 3
            fi
            TEMP_CRIT="$2"
            shift
            ;;
        --temp-crit=*)
            TEMP_CRIT="${1#*=}"
            ;;
        --used-warn)
            if [ "$#" -lt 2 ]; then
                err "option $1 requires a value"
                exit 3
            fi
            USED_WARN="$2"
            shift
            ;;
        --used-warn=*)
            USED_WARN="${1#*=}"
            ;;
        --used-crit)
            if [ "$#" -lt 2 ]; then
                err "option $1 requires a value"
                exit 3
            fi
            USED_CRIT="$2"
            shift
            ;;
        --used-crit=*)
            USED_CRIT="${1#*=}"
            ;;
        --spare-warn)
            if [ "$#" -lt 2 ]; then
                err "option $1 requires a value"
                exit 3
            fi
            SPARE_WARN="$2"
            shift
            ;;
        --spare-warn=*)
            SPARE_WARN="${1#*=}"
            ;;
        --short-test)
            SELF_TEST="short"
            ;;
        --long-test)
            SELF_TEST="long"
            ;;
        --abort-test)
            ABORT_TEST=1
            ;;
        --no-spin-up)
            NO_SPIN_UP=1
            ;;
        --no-color)
            NO_COLOR_FLAG=1
            ;;
        --quiet)
            QUIET=1
            ;;
        --)
            shift
            while [ "$#" -gt 0 ]; do
                DEVICES+=("$1")
                shift
            done
            break
            ;;
        -*)
            err "unknown option: $1"
            usage >&2
            exit 3
            ;;
        *)
            DEVICES+=("$1")
            ;;
    esac
    shift
done

init_colors

if [ "$ABORT_TEST" -eq 1 ] && [ -n "$SELF_TEST" ]; then
    err "--abort-test cannot be combined with --short-test or --long-test"
    exit 3
fi

for value in "$TEMP_WARN" "$TEMP_CRIT" "$USED_WARN" "$USED_CRIT" "$SPARE_WARN"; do
    if ! is_uint "$value"; then
        err "threshold values must be non-negative integers: $value"
        exit 3
    fi
done

if [ "$TEMP_WARN" -gt "$TEMP_CRIT" ]; then
    err "--temp-warn must be less than or equal to --temp-crit"
    exit 3
fi

if [ "$USED_WARN" -gt "$USED_CRIT" ]; then
    err "--used-warn must be less than or equal to --used-crit"
    exit 3
fi

if [ "$SPARE_WARN" -gt 100 ]; then
    err "--spare-warn must be between 0 and 100"
    exit 3
fi

# --- Discovery and SMART output helpers -------------------------------------
discover_devices() {
    local name type device found=0

    if command -v lsblk >/dev/null 2>&1; then
        while read -r name type; do
            [ -n "$name" ] || continue
            [ "$type" = "disk" ] || continue
            printf '/dev/%s\n' "$name"
            found=1
        done < <(lsblk -dn -o NAME,TYPE 2>/dev/null)
    fi

    if [ "$found" -eq 0 ]; then
        for device in /dev/sd? /dev/nvme?n? /dev/vd? /dev/xvd?; do
            if [ -b "$device" ]; then
                printf '%s\n' "$device"
            fi
        done
    fi
}

dedupe_devices() {
    local device
    local -A seen=()
    local -a unique=()

    for device in "${DEVICES[@]}"; do
        [ -n "$device" ] || continue
        case "$device" in
            /dev/*) ;;
            *) device="/dev/$device" ;;
        esac
        if [ -z "${seen[$device]:-}" ]; then
            seen[$device]=1
            unique+=("$device")
        fi
    done

    DEVICES=("${unique[@]}")
}

list_devices() {
    printf 'Physical disks (lsblk):\n'
    if command -v lsblk >/dev/null 2>&1; then
        lsblk -dno NAME,SIZE,MODEL,TYPE 2>/dev/null |
            awk '$NF == "disk" { NF--; print "  " $0 }'
    else
        printf '  lsblk not available\n'
    fi

    printf '\nsmartctl --scan:\n'
    if command -v smartctl >/dev/null 2>&1; then
        smartctl --scan 2>/dev/null | sed 's/^/  /'
    else
        printf '  smartctl not available\n'
    fi
}

read_smart() {
    local device="$1"
    local -a args=(smartctl -x)

    if [ -n "$DEVICE_TYPE" ]; then
        args+=(-d "$DEVICE_TYPE")
    fi

    if [ "$NO_SPIN_UP" -eq 1 ]; then
        case "$device" in
            /dev/sd*|/dev/hd*) args+=(-n standby) ;;
        esac
    fi

    args+=("$device")
    SMART_OUTPUT="$("${args[@]}" 2>&1)"
    SMART_RC=$?
}

# Return the value of the first line containing "<label>:".
get_field() {
    local label="$1"
    printf '%s\n' "$SMART_OUTPUT" | awk -v label="$label" '
        index($0, label ":") {
            sub(/^[^:]*:[[:space:]]*/, "", $0)
            print
            exit
        }
    '
}

# Return the value of the last line containing "<label>:".
get_field_last() {
    local label="$1"
    printf '%s\n' "$SMART_OUTPUT" | awk -v label="$label" '
        index($0, label ":") {
            sub(/^[^:]*:[[:space:]]*/, "", $0)
            value = $0
        }
        END { if (value != "") print value }
    '
}

# Extract the first decimal number from a string, ignoring thousands separators.
first_int() {
    printf '%s' "$1" | tr -d ',' | grep -oE '[0-9]+' | head -n 1
}

# Raw value of a SATA SMART attribute by ID (the first token of RAW_VALUE).
sata_attr_raw() {
    local id="$1"
    printf '%s\n' "$SMART_OUTPUT" | awk -v id="$id" '
        $1 == id && NF >= 10 { print $10; exit }
    '
}

check_temp() {
    local temp="$1"

    if [ "$temp" -ge "$TEMP_CRIT" ]; then
        crit "Temperature: ${temp} C (critical >= ${TEMP_CRIT} C)"
    elif [ "$temp" -ge "$TEMP_WARN" ]; then
        warn "Temperature: ${temp} C (warning >= ${TEMP_WARN} C)"
    else
        ok "Temperature: ${temp} C"
    fi
}

# --- Individual checks ------------------------------------------------------
check_health() {
    local health support

    health="$(get_field 'SMART overall-health self-assessment test result')"
    if [ -z "$health" ]; then
        health="$(get_field 'SMART Health Status')"
    fi

    if [ -z "$health" ]; then
        crit "Overall SMART health: not reported"
    else
        case "$health" in
            PASSED|OK) ok "Overall SMART health: $health" ;;
            *) crit "Overall SMART health: $health" ;;
        esac
    fi

    support="$(get_field_last 'SMART support is')"
    if [ -n "$support" ]; then
        case "$support" in
            *Enabled*) ok "SMART support: Enabled" ;;
            *Disabled*|*Unavailable*) warn "SMART support: $support" ;;
            *) info "SMART support: $support" ;;
        esac
    fi
}

is_nvme_device() {
    case "$1" in
        /dev/nvme*) return 0 ;;
    esac

    printf '%s\n' "$SMART_OUTPUT" | grep -qE '^NVMe Version:|^NVMe Command Set|^Namespace 1'
}

check_nvme() {
    local cw spare spare_threshold used media errors temp hours unsafe

    cw="$(get_field 'Critical Warning' | awk '{print $1}' | tr '[:upper:]' '[:lower:]')"
    if [ -n "$cw" ]; then
        case "$cw" in
            0x00|0x0|0|00) ok "Critical Warning: $cw" ;;
            *) crit "Critical Warning: $cw (non-zero)" ;;
        esac
    else
        info "Critical Warning: not reported"
    fi

    spare="$(first_int "$(get_field 'Available Spare')")"
    spare_threshold="$(first_int "$(get_field 'Available Spare Threshold')")"
    if [ -n "$spare" ]; then
        if [ -n "$spare_threshold" ] && [ "$spare" -lt "$spare_threshold" ]; then
            crit "Available Spare: ${spare}% is below the drive threshold ${spare_threshold}%"
        elif [ "$spare" -lt "$SPARE_WARN" ]; then
            warn "Available Spare: ${spare}% is below the warning threshold ${SPARE_WARN}%"
        else
            ok "Available Spare: ${spare}% (threshold ${spare_threshold:-n/a}%)"
        fi
    fi

    used="$(first_int "$(get_field 'Percentage Used')")"
    if [ -n "$used" ]; then
        if [ "$used" -ge "$USED_CRIT" ]; then
            crit "Percentage Used: ${used}% (critical >= ${USED_CRIT}%)"
        elif [ "$used" -ge "$USED_WARN" ]; then
            warn "Percentage Used: ${used}% (warning >= ${USED_WARN}%)"
        else
            ok "Percentage Used: ${used}%"
        fi
    fi

    media="$(first_int "$(get_field 'Media and Data Integrity Errors')")"
    if [ -n "$media" ]; then
        if [ "$media" -gt 0 ]; then
            crit "Media and Data Integrity Errors: $media"
        else
            ok "Media and Data Integrity Errors: 0"
        fi
    fi

    errors="$(first_int "$(get_field 'Error Information Log Entries')")"
    if [ -n "$errors" ]; then
        if [ "$errors" -gt 0 ]; then
            warn "Error Information Log Entries: $errors"
        else
            ok "Error Information Log Entries: 0"
        fi
    fi

    temp="$(first_int "$(get_field 'Temperature')")"
    if [ -n "$temp" ]; then
        check_temp "$temp"
    fi

    hours="$(first_int "$(get_field 'Power On Hours')")"
    if [ -n "$hours" ]; then
        info "Power On Hours: $hours"
    fi

    unsafe="$(first_int "$(get_field 'Unsafe Shutdowns')")"
    if [ -n "$unsafe" ]; then
        info "Unsafe Shutdowns: $unsafe"
    fi
}

check_sata_attr() {
    local id="$1"
    local name="$2"
    local severity="$3"
    local raw value

    raw="$(sata_attr_raw "$id")"
    [ -n "$raw" ] || return 0

    value="$(first_int "$raw")"
    [ -n "$value" ] || return 0

    if [ "$value" -gt 0 ]; then
        if [ "$severity" = "crit" ]; then
            crit "$name: $value"
        else
            warn "$name: $value"
        fi
    else
        ok "$name: 0"
    fi
}

check_sata() {
    local failing ata_errors temp

    if ! printf '%s\n' "$SMART_OUTPUT" | grep -q '^ID# ATTRIBUTE_NAME'; then
        info "No ATA SMART attribute table found; skipping SATA counters"
        return 0
    fi

    check_sata_attr 5   "Reallocated_Sector_Ct"     warn
    check_sata_attr 10  "Spin_Retry_Count"          warn
    check_sata_attr 184 "End-to-End_Error"          warn
    check_sata_attr 187 "Reported_Uncorrect"        warn
    check_sata_attr 188 "Command_Timeout"           warn
    check_sata_attr 196 "Reallocated_Event_Count"   warn
    check_sata_attr 197 "Current_Pending_Sector"    crit
    check_sata_attr 198 "Offline_Uncorrectable"     crit
    check_sata_attr 199 "UDMA_CRC_Error_Count"      warn

    failing="$(printf '%s\n' "$SMART_OUTPUT" | awk '
        $1 ~ /^[0-9]+$/ && NF >= 10 && $9 != "-" {
            printf "%s%s (%s)", sep, $2, $9
            sep = ", "
        }
    ')"
    if [ -n "$failing" ]; then
        crit "SMART prefail attribute(s) at or past threshold: $failing"
    fi

    ata_errors="$(first_int "$(get_field 'ATA Error Count')")"
    if [ -n "$ata_errors" ]; then
        if [ "$ata_errors" -gt 0 ]; then
            warn "ATA Error Count: $ata_errors"
        else
            ok "ATA Error Count: 0"
        fi
    fi

    temp="$(first_int "$(sata_attr_raw 194)")"
    if [ -z "$temp" ]; then
        temp="$(first_int "$(get_field 'Current Drive Temperature')")"
    fi
    if [ -z "$temp" ]; then
        temp="$(first_int "$(get_field 'Temperature')")"
    fi
    if [ -n "$temp" ]; then
        check_temp "$temp"
    fi
}

check_selftest_log() {
    local failed summary

    if ! printf '%s\n' "$SMART_OUTPUT" | grep -q '^# '; then
        info "SMART self-test log: no entries recorded"
        return 0
    fi

    failed="$(printf '%s\n' "$SMART_OUTPUT" | awk '
        /^#/ && $0 !~ /Completed without error/ && $0 !~ /in progress/ && $0 !~ /Aborted by host/ { print }
    ')"

    if [ -z "$failed" ]; then
        ok "SMART self-test log: no failures"
        return 0
    fi

    summary="$(printf '%s\n' "$failed" | head -n 3 | tr '\n' '; ')"

    if printf '%s\n' "$failed" | grep -qiE 'failure|failed|error'; then
        crit "SMART self-test log contains failure(s): $summary"
    else
        warn "SMART self-test log contains non-success result(s): $summary"
    fi
}

check_raid() {
    local md dev degraded sync found=0

    for md in /sys/block/md*/md; do
        [ -d "$md" ] || continue
        found=1

        dev="/dev/$(basename "$(dirname "$md")")"
        degraded=""
        if [ -r "$md/degraded" ]; then
            read -r degraded < "$md/degraded" || true
        fi
        sync=""
        if [ -r "$md/sync_action" ]; then
            read -r sync < "$md/sync_action" || true
        fi

        if [ "$degraded" = "1" ]; then
            crit "$dev: RAID array is degraded"
        elif [ "$degraded" = "0" ]; then
            ok "$dev: RAID array is healthy"
        else
            info "$dev: RAID degraded state unavailable"
        fi

        case "$sync" in
            ""|idle) ;;
            *) info "$dev: sync_action=$sync (rebuild/resync in progress)" ;;
        esac
    done

    if [ "$found" -eq 0 ]; then
        info "No Linux md RAID arrays found"
    fi
}

print_device_header() {
    local dev="$1"
    local model serial

    [ "$QUIET" -eq 0 ] || return 0

    model="$(get_field 'Device Model')"
    if [ -z "$model" ]; then
        model="$(get_field 'Model Number')"
    fi
    if [ -z "$model" ]; then
        model="$(get_field 'Product')"
    fi

    serial="$(get_field 'Serial Number')"
    if [ -z "$serial" ]; then
        serial="$(get_field 'Serial number')"
    fi

    printf '\n%s== %s ==%s\n' "$C_BOLD" "$dev" "$C_RESET"
    if [ -n "$model" ]; then
        printf '  Model:  %s\n' "$model"
    fi
    if [ -n "$serial" ]; then
        printf '  Serial: %s\n' "$serial"
    fi
}

check_device() {
    local dev="$1"

    DEVICE_COUNT=$((DEVICE_COUNT + 1))

    if [ ! -b "$dev" ]; then
        if [ "$QUIET" -eq 0 ]; then
            printf '\n%s== %s ==%s\n' "$C_BOLD" "$dev" "$C_RESET"
        fi
        crit "$dev: not a block device"
        return 0
    fi

    read_smart "$dev"
    print_device_header "$dev"

    if [ "$NO_SPIN_UP" -eq 1 ] &&
       printf '%s\n' "$SMART_OUTPUT" | grep -qiE 'Device is in (STANDBY|SLEEP) mode'; then
        info "$dev: skipped (device is in standby mode; --no-spin-up)"
        return 0
    fi

    if [ "$SMART_RC" -ne 0 ] && [ "$QUIET" -eq 0 ]; then
        info "smartctl exit status: $SMART_RC"
    fi

    if (( SMART_RC & 2 )); then
        crit "$dev: smartctl could not open or identify the device"
        return 0
    fi
    if (( SMART_RC & 1 )); then
        crit "$dev: smartctl command line error"
        return 0
    fi
    if (( SMART_RC & 4 )); then
        crit "$dev: a SMART command failed"
    fi
    if (( SMART_RC & 8 )); then
        crit "$dev: SMART status reports DISK FAILING"
    fi

    if [ "$DO_HEALTH" -eq 1 ]; then
        check_health
    fi

    if [ "$DO_COUNTERS" -eq 1 ]; then
        if is_nvme_device "$dev"; then
            check_nvme
        else
            check_sata
        fi
    fi

    if [ "$DO_SELFTEST" -eq 1 ]; then
        check_selftest_log
    fi
}

# --- Self-test actions ------------------------------------------------------
run_self_test() {
    local kind="$1"
    local dev
    local -a args

    for dev in "${DEVICES[@]}"; do
        DEVICE_COUNT=$((DEVICE_COUNT + 1))

        if [ "$QUIET" -eq 0 ]; then
            printf '\n%s== %s ==%s\n' "$C_BOLD" "$dev" "$C_RESET"
        fi

        if [ ! -b "$dev" ]; then
            crit "$dev: not a block device"
            continue
        fi

        note "Starting $kind SMART self-test; it runs in the background and can affect I/O"
        args=(smartctl -t "$kind")
        if [ -n "$DEVICE_TYPE" ]; then
            args+=(-d "$DEVICE_TYPE")
        fi
        args+=("$dev")

        if "${args[@]}"; then
            ok "Self-test started; review it later with --selftest"
        else
            crit "$dev: failed to start the self-test"
        fi
    done
}

abort_self_test() {
    local dev
    local -a args

    for dev in "${DEVICES[@]}"; do
        DEVICE_COUNT=$((DEVICE_COUNT + 1))

        if [ "$QUIET" -eq 0 ]; then
            printf '\n%s== %s ==%s\n' "$C_BOLD" "$dev" "$C_RESET"
        fi

        if [ ! -b "$dev" ]; then
            crit "$dev: not a block device"
            continue
        fi

        args=(smartctl -X)
        if [ -n "$DEVICE_TYPE" ]; then
            args+=(-d "$DEVICE_TYPE")
        fi
        args+=("$dev")

        if "${args[@]}"; then
            ok "Self-test abort requested"
        else
            crit "$dev: failed to abort the self-test"
        fi
    done
}

# --- Summary and main -------------------------------------------------------
print_summary() {
    printf '\n%sSummary%s\n' "$C_BOLD" "$C_RESET"
    printf '  Devices checked: %d\n' "$DEVICE_COUNT"
    printf '  Warnings: %d\n' "$WARN_COUNT"
    printf '  Critical: %d\n' "$CRIT_COUNT"
}

exit_with_status() {
    if [ "$CRIT_COUNT" -gt 0 ]; then
        printf 'Result: %sCRITICAL%s\n' "$C_RED" "$C_RESET"
        exit 2
    elif [ "$WARN_COUNT" -gt 0 ]; then
        printf 'Result: %sWARNING%s\n' "$C_YELLOW" "$C_RESET"
        exit 1
    else
        printf 'Result: %sOK%s\n' "$C_GREEN" "$C_RESET"
        exit 0
    fi
}

if [ "$LIST_ONLY" -eq 1 ]; then
    list_devices
    exit 0
fi

if [ "$(id -u)" -ne 0 ]; then
    err "must be run as root because smartctl needs raw device access"
    err "try: sudo $0"
    exit 3
fi

if ! command -v smartctl >/dev/null 2>&1; then
    err "smartctl not found; install smartmontools"
    exit 3
fi

if [ "${#DEVICES[@]}" -eq 0 ]; then
    mapfile -t DEVICES < <(discover_devices)
fi
dedupe_devices

if [ "$DO_HEALTH" -eq 0 ] && [ "$DO_COUNTERS" -eq 0 ] &&
   [ "$DO_SELFTEST" -eq 0 ] && [ "$DO_RAID" -eq 0 ]; then
    err "no checks selected"
    exit 3
fi

if [ "$DO_HEALTH" -eq 1 ] || [ "$DO_COUNTERS" -eq 1 ] || [ "$DO_SELFTEST" -eq 1 ]; then
    if [ "${#DEVICES[@]}" -eq 0 ]; then
        err "no physical disks found; use --list or --device /dev/sdX"
        exit 3
    fi
fi

if [ -n "$SELF_TEST" ] || [ "$ABORT_TEST" -eq 1 ]; then
    if [ "${#DEVICES[@]}" -eq 0 ]; then
        err "no physical disks found; use --list or --device /dev/sdX"
        exit 3
    fi
fi

if [ -n "$SELF_TEST" ]; then
    run_self_test "$SELF_TEST"
    print_summary
    exit_with_status
fi

if [ "$ABORT_TEST" -eq 1 ]; then
    abort_self_test
    print_summary
    exit_with_status
fi

if [ "$DO_HEALTH" -eq 1 ] || [ "$DO_COUNTERS" -eq 1 ] || [ "$DO_SELFTEST" -eq 1 ]; then
    for device in "${DEVICES[@]}"; do
        check_device "$device"
    done
fi

if [ "$DO_RAID" -eq 1 ]; then
    if [ "$QUIET" -eq 0 ]; then
        printf '\n%s== RAID arrays ==%s\n' "$C_BOLD" "$C_RESET"
    fi
    check_raid
fi

print_summary
exit_with_status
