#!/bin/bash
# Hardware detection and configuration

# shellcheck source=../../helpers/all.sh
source "$RIG_INSTALL/helpers/all.sh"

log_info "Detecting and configuring hardware"

run_logged "$RIG_INSTALL/config/hardware/asus.sh" || exit "$?"
run_logged "$RIG_INSTALL/config/hardware/nvidia.sh" || exit "$?"

log_success "Hardware configuration completed"
