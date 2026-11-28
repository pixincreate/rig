#!/bin/bash
# Error diagnostics for setup entry points and logged workers.

setup_failed() {
  local child_status="$1" command="$2" script="$3" line="$4"
  local setup_status="${5:-1}"

  trap - ERR
  case "$child_status" in
    130|143) setup_status=$child_status ;;
  esac

  printf '\n[ERROR] Setup failed (status: %s; command status: %s)\n' \
    "$setup_status" "$child_status" >&2
  printf '[ERROR] Script: %s\n[ERROR] Line: %s\n[ERROR] Command: %s\n' \
    "$script" "$line" "$command" >&2
  printf '[ERROR] Log: %s\n' \
    "${RIG_INSTALL_LOG_FILE:-$HOME/.local/state/rig/install.log}" >&2
  exit "$setup_status"
}
