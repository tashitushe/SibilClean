#!/bin/bash
# SibilClean local-only dispatcher. Never executes legacy Mole launcher or mutators.
set -euo pipefail
DIR="${BASH_SOURCE[0]%/*}"
export STAT_BSD=/usr/bin/stat SYSCTL_CMD=/usr/sbin/sysctl MOLE_FILE_OPS_LOADED=1
case "${1:-}" in
  health) /bin/bash "$DIR/lib/check/health_json.sh" ;;
  purge-catalog) source "$DIR/purge-catalog.sh"; printf '%s\n' "${MOLE_PURGE_TARGETS[@]}" ;;
  slim-plan) [[ $# == 2 && -f "$2" && ! -L "$2" ]]; source "$DIR/slim-read.sh"; slim_arm_slice "$2" ;;
  slim) [[ $# == 2 && -f "$2" && ! -L "$2" ]]; source "$DIR/slim-read.sh"; slim_intel_bytes "$2" ;;
  installer) [[ $# == 2 && -f "$2" && ! -L "$2" ]]; source "$DIR/installer-read.sh"; handle_candidate_file "$2" ;;
  *) exit 64 ;;
esac
