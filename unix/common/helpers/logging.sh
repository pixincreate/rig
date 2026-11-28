#!/bin/bash
# Common logging functions for rig
# Shared between Fedora and macOS

# ANSI color codes
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
MAGENTA='\033[0;35m'
RESET='\033[0m'

# Log file for run_logged (can be overridden by platform scripts)
RIG_INSTALL_LOG_FILE="${RIG_INSTALL_LOG_FILE:-$HOME/.local/state/rig/install.log}"

# Check if output is a TTY for color support
__use_color() {
    [[ -t 1 ]]
}

log_info() {
    if __use_color; then
        echo -e "${BLUE}[INFO]${RESET} $*"
    else
        echo "[INFO] $*"
    fi
}

log_success() {
    if __use_color; then
        echo -e "${GREEN}[SUCCESS]${RESET} $*"
    else
        echo "[SUCCESS] $*"
    fi
}

log_warning() {
    if __use_color; then
        echo -e "${YELLOW}[WARNING]${RESET} $*" >&2
    else
        echo "[WARNING] $*" >&2
    fi
}

log_error() {
    if __use_color; then
        echo -e "${RED}[ERROR]${RESET} $*" >&2
    else
        echo "[ERROR] $*" >&2
    fi
}

log_section() {
    echo ""
    echo -e "${MAGENTA}=== $* ===${RESET}"
    echo ""
}

log_header() {
    echo ""
    echo "================================================================================"
    echo "$*"
    echo "================================================================================"
    echo ""
}

# Run a script in a subshell with logging
# Usage: run_logged /path/to/script.sh
run_logged() {
    local script="$1"
    export CURRENT_SCRIPT="$script"

    local log_dir
    log_dir=$(dirname "$RIG_INSTALL_LOG_FILE")
    if ! mkdir -p "$log_dir"; then
        log_error "Cannot create log directory: $log_dir"
        return 1
    fi

    # Truncate log on first run of the session
    if [[ -z "${RIG_LOG_INITIALIZED:-}" ]]; then
        if ! echo "[$(date '+%Y-%m-%d %H:%M:%S')] Rig install started" >"$RIG_INSTALL_LOG_FILE"; then
            log_error "Cannot write setup log: $RIG_INSTALL_LOG_FILE"
            return 1
        fi
        export RIG_LOG_INITIALIZED=1
    fi

    if ! echo "[$(date '+%Y-%m-%d %H:%M:%S')] Starting: $script" >>"$RIG_INSTALL_LOG_FILE"; then
        log_error "Cannot write setup log: $RIG_INSTALL_LOG_FILE"
        return 1
    fi

    # Run interactively: stdin passes through, output goes to both console and log
    # A fresh shell keeps worker error handling active even when the caller
    # checks run_logged in a conditional. Capture both statuses before logging.
    local -a results
    # shellcheck disable=SC2016 # The worker shell expands the command and trap.
    if env RIG_INSTALL="$RIG_INSTALL" "$BASH" -Ee -o pipefail -c '
        source "$1"
        trap '\''setup_failed "$?" "$BASH_COMMAND" "${BASH_SOURCE[0]:-$0}" "$LINENO" "$?"'\'' ERR
        trap "exit 130" INT
        source "$2"
        source "$3"
    ' rig-worker "${BASH_SOURCE[0]%/*}/setup.sh" "$RIG_INSTALL/helpers/all.sh" "$script" \
        2>&1 | tee -a "$RIG_INSTALL_LOG_FILE"; then
        results=("${PIPESTATUS[@]}")
    else
        results=("${PIPESTATUS[@]}")
    fi

    local exit_code=${results[0]}
    if (( results[1] != 0 )); then
        log_error "Logging failed: $script (tee status: ${results[1]}; worker status: $exit_code)"
        (( exit_code != 0 )) || exit_code=1
    fi

    if (( exit_code == 0 )); then
        if ! echo "[$(date '+%Y-%m-%d %H:%M:%S')] Completed: $script" >>"$RIG_INSTALL_LOG_FILE"; then
            log_error "Cannot write setup log: $RIG_INSTALL_LOG_FILE"
            return 1
        fi
        unset CURRENT_SCRIPT
    else
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] Failed: $script (exit code: $exit_code)" >>"$RIG_INSTALL_LOG_FILE" ||
            log_error "Cannot write setup log: $RIG_INSTALL_LOG_FILE"
    fi

    return "$exit_code"
}

# Abort with error message
# Usage: abort "message"
abort() {
    log_error "$1"
    exit 1
}
