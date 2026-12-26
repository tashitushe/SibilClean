#!/bin/bash
# Extracted from Mole V1.78.0 bin/slim.sh; GPL-3.0
slim_fat_slices() {
    local file="$1" entry n i p cpu sub arch off size file_size
    local -a b=()
    # Read up to max nfat (16) * 32-byte fat64 entries + 8-byte header in one od call.
    IFS=$' \t\n' read -r -d '' -a b < <(od -An -v -tu1 -N 520 "$file" 2> /dev/null) || true
    [[ ${#b[@]} -ge 8 ]] || return 1
    case "${b[0]} ${b[1]} ${b[2]} ${b[3]}" in
        "202 254 186 190") entry=20 ;; # FAT_MAGIC
        "202 254 186 191") entry=32 ;; # FAT_MAGIC_64
        *) return 1 ;;
    esac
    n=$(((b[4] << 24) | (b[5] << 16) | (b[6] << 8) | b[7]))
    ((n >= 1 && n <= 16)) || return 1
    [[ ${#b[@]} -ge $((8 + n * entry)) ]] || return 1
    file_size=$("$STAT_BSD" -f %z "$file" 2> /dev/null) || return 1

    for ((i = 0; i < n; i++)); do
        p=$((8 + i * entry))
        cpu=$(((b[p] << 24) | (b[p + 1] << 16) | (b[p + 2] << 8) | b[p + 3]))
        sub=$(((b[p + 5] << 16) | (b[p + 6] << 8) | b[p + 7]))
        if [[ $entry -eq 20 ]]; then
            off=$(((b[p + 8] << 24) | (b[p + 9] << 16) | (b[p + 10] << 8) | b[p + 11]))
            size=$(((b[p + 12] << 24) | (b[p + 13] << 16) | (b[p + 14] << 8) | b[p + 15]))
        else
            off=$(((b[p + 8] << 56) | (b[p + 9] << 48) | (b[p + 10] << 40) | (b[p + 11] << 32) | (\
                b[p + 12] << 24) | (b[p + 13] << 16) | (b[p + 14] << 8) | b[p + 15]))
            size=$(((b[p + 16] << 56) | (b[p + 17] << 48) | (b[p + 18] << 40) | (b[p + 19] << 32) | (\
                b[p + 20] << 24) | (b[p + 21] << 16) | (b[p + 22] << 8) | b[p + 23]))
        fi
        ((off > 0 && size > 0 && off + size <= file_size)) || return 1
        case "$cpu:$sub" in
            16777228:2) arch=arm64e ;; # CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64E
            16777228:*) arch=arm64 ;;
            16777223:8) arch=x86_64h ;; # CPU_TYPE_X86_64, CPU_SUBTYPE_X86_64_H
            16777223:*) arch=x86_64 ;;
            7:*) arch=i386 ;;
            *) arch=other ;;
        esac
        printf '%s %s %s\n' "$arch" "$off" "$size"
    done
}

# Print "<offset> <size> <intel bytes>" when the file holds exactly one arm64
# slice plus Intel slices and nothing else; that slice is the whole slimmed
# file. Any arm64e slice leaves the file alone: macOS refuses third-party
# arm64e code unless the arm64e ABI is enabled, so such an app may be running
# its Intel slice today and would have nothing left that runs.
slim_arm_slice() {
    local file="$1" slices arch off size
    local arm_count=0 arm_off=0 arm_size=0 intel=0
    slices=$(slim_fat_slices "$file") || return 1
    while read -r arch off size; do
        case "$arch" in
            arm64)
                arm_count=$((arm_count + 1))
                arm_off=$off
                arm_size=$size
                ;;
            x86_64 | x86_64h | i386) intel=$((intel + size)) ;;
            *) return 1 ;;
        esac
    done < <(printf '%s\n' "$slices")
    [[ $arm_count -eq 1 && $intel -gt 0 ]] || return 1
    printf '%s %s %s\n' "$arm_off" "$arm_size" "$intel"
}

# Bytes of Intel slices in a universal file that also runs natively.
slim_intel_bytes() {
    local info
    info=$(slim_arm_slice "$1") || return 1
    printf '%s\n' "${info##* }"
}

