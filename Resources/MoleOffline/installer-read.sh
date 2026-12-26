#!/bin/bash
# Extracted Mole installer classifier; zip inspection intentionally unavailable offline.
is_installer_zip() { return 1; }
handle_candidate_file() {
    local file="$1"

    [[ -L "$file" ]] && return 0 # Skip symlinks explicitly
    case "$file" in
        *.[dD][mM][gG] | *.[pP][kK][gG] | *.[mM][pP][kK][gG] | *.[iI][sS][oO] | *.[xX][iI][pP])
            printf '%s\0' "$file"
            ;;
        *.[zZ][iI][pP])
            [[ -r "$file" ]] || return 0
            local zip_rc=0
            is_installer_zip "$file" "${2:-}" 2> /dev/null || zip_rc=$?
            case "$zip_rc" in
                0) printf '%s\0' "$file" ;;
                1) return 0 ;;
                *)
                    # One slow archive (an iCloud file that has to download
                    # first, or a huge listing) is skipped like an unreadable
                    # one. Only the shared deadline or a signal stops the scan.
                    if mole_rc_timeout "$zip_rc" &&
                        _mole_timeout_with_deadline 1 "${2:-}" > /dev/null; then
                        return 0
                    fi
                    return "$zip_rc"
                    ;;
            esac
            ;;
    esac
}

