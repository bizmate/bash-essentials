#!/usr/bin/env bash
set -u

# --- Environment Variable Handling ---
: "${REMOTE:?env variable REMOTE is required}"
: "${REMOTE_PATH:?env variable REMOTE_PATH is required}"

# Configuration
if [ -z "${LOCAL_MOCK_DIR:-}" ]; then
    LOCAL_MOCK_DIR="$(mktemp -d "/tmp/rsync_retention_XXXXXX")"
fi
DAYS_TO_KEEP="${DAYS_TO_KEEP:-30}"
ALLOWED_EXT="${ALLOWED_EXT:-.tar.gz|.zip|.bak|.sql|.mp4|.jpg}" # Pipe separated extensions
PROTECT_LIST=".ssh|.bashrc|.profile|logs|authorized_keys"           # System files to never touch
LOG_FILE="retention_run_$(date +%Y%m%d_%H%M%S).log"
APPLY_CHANGES="${APPLY_CHANGES:-0}" # Set to 1/true/yes/on to execute real deletion sync

# Setup Logging (Local only)
exec > >(tee -a "$LOG_FILE") 2>&1

{
    echo "=== STARTING RUN: $(date) ==="
    echo "Remote: $REMOTE:$REMOTE_PATH"
    echo "Local mock dir: $LOCAL_MOCK_DIR"
    echo "Retention days: $DAYS_TO_KEEP"
    case "${APPLY_CHANGES,,}" in
        1|true|yes|on)
            RSYNC_DRY_RUN_FLAG=""
            echo "Apply mode: ENABLED (real sync)"
            ;;
        *)
            RSYNC_DRY_RUN_FLAG="--dry-run"
            echo "Apply mode: DISABLED (dry run)"
            ;;
    esac
    mkdir -p "$LOCAL_MOCK_DIR"
    THRESHOLD=$((DAYS_TO_KEEP * 86400))
    CURRENT_TIME=$(date +%s)
    KEEP_COUNT=0
    DELETE_COUNT=0
    DELETE_LIST_FILE="$LOCAL_MOCK_DIR/delete-list.txt"
    : > "$DELETE_LIST_FILE"

    echo "--- Phase 1: Listing Remote Files ---"
    RAW_LIST=$(rsync -r --list-only "$REMOTE:$REMOTE_PATH/")
    if [ -z "$RAW_LIST" ]; then
        echo "No files returned by rsync list. Exiting."
        exit 0
    fi

    echo "--- Phase 2: Parsing Metadata From rsync Listing ---"
    METADATA=$(
        echo "$RAW_LIST" | awk -v ext="$ALLOWED_EXT" -v protect="$PROTECT_LIST" '
            $1 ~ /^d/ { next }  # Skip directories
            NF < 5 { next }     # Skip malformed lines
            {
                date_field=$3
                time_field=$4

                $1=$2=$3=$4=""
                sub(/^ +/, "", $0)
                path=$0

                if (path ~ "("protect")") next
                if (path !~ "("ext")$") next

                gsub(/\//, " ", date_field)
                split(time_field, t, ":")
                epoch=mktime(date_field " " t[1] " " t[2] " " t[3])
                if (epoch > 0) {
                    print epoch ":" path
                } else {
                    print "WARN: Could not parse timestamp for " path > "/dev/stderr"
                }
            }
        '
    )

    if [ -z "$METADATA" ]; then
        echo "No matching files found. Exiting."
        exit 0
    fi

    echo "--- Phase 3: Evaluation ---"
    printf '%-6s | %-9s | %s\n' "ACTION" "AGE(DAYS)" "FILE"
    echo "-----------------------------------------------"

    # Stream metadata instead of storing everything in one shell variable.
    while IFS= read -r line; do
        [ -z "$line" ] && continue

        mtime="${line%%:*}"
        full_remote_path="${line#*:}"
        rel_path=${full_remote_path#"$REMOTE_PATH"/}

        case "$mtime" in
            ''|*[!0-9]*)
                echo "WARN: Skipping malformed metadata line: $line"
                continue
                ;;
        esac

        age_seconds=$((CURRENT_TIME - mtime))
        age_days=$((age_seconds / 86400))

        if [ "$age_seconds" -lt "$THRESHOLD" ]; then
            # File is NEW: Keep it (no delete entry added)
            KEEP_COUNT=$((KEEP_COUNT + 1))
            printf '%-6s | %-9s | %s\n' "KEEP" "$age_days" "$rel_path"
        else
            # File is OLD: mark explicitly for deletion
            DELETE_COUNT=$((DELETE_COUNT + 1))
            mkdir -p "$LOCAL_MOCK_DIR/$(dirname "$rel_path")" || {
                echo "ERROR: Failed creating local directory for delete candidate $rel_path"
                exit 1
            }
            printf '%s\n' "$rel_path" >> "$DELETE_LIST_FILE"
            printf '%-6s | %-9s | %s\n' "DELETE" "$age_days" "$rel_path"
        fi
    done <<< "$METADATA"

    echo "--- Phase 3 Summary ---"
    echo "KEEP:   $KEEP_COUNT"
    echo "DELETE: $DELETE_COUNT"

    if [ -n "$RSYNC_DRY_RUN_FLAG" ]; then
        echo "--- Phase 4: Syncing (DRY RUN, explicit delete list only) ---"
    else
        echo "--- Phase 4: Syncing (REAL RUN, explicit delete list only) ---"
    fi
    if [ "$DELETE_COUNT" -eq 0 ]; then
        echo "No files marked for deletion. Nothing to sync."
        rm -rf "$LOCAL_MOCK_DIR"
        echo "=== Run Finished. Check $LOG_FILE ==="
        exit 0
    fi

    rsync -rv $RSYNC_DRY_RUN_FLAG --delete-missing-args --files-from="$DELETE_LIST_FILE" \
        "$LOCAL_MOCK_DIR/" "$REMOTE:$REMOTE_PATH/"

    rm -rf "$LOCAL_MOCK_DIR"
    echo "=== Run Finished. Check $LOG_FILE ==="
}
