#!/bin/bash
# Homebrew Cask (GUI apps) installation

echo "Installing Homebrew Cask packages"

package_file="$RIG_PATH/packages/cask.packages"

if [[ ! -f "$package_file" ]]; then
    log_error "Package file not found: $package_file"
    return 1
fi

# Ensure Homebrew is installed
if ! command -v brew &>/dev/null; then
    log_error "Homebrew is not installed"
    return 1
fi

# Read packages into array (compatible with bash 3.2)
packages=()
while IFS= read -r line || [[ -n "$line" ]]; do
    # Skip comments and empty lines
    [[ "$line" =~ ^#.*$ ]] && continue
    [[ -z "$line" ]] && continue
    packages+=("$line")
done < "$package_file"

if [[ ${#packages[@]} -eq 0 ]]; then
    log_info "No cask packages to install"
    return 0
fi

log_info "Installing ${#packages[@]} cask packages"

installed=0
skipped=0
failed=0

for package in "${packages[@]}"; do
    if brew list --cask "$package" &>/dev/null; then
        log_info "Already installed: $package"
        skipped=$((skipped + 1))
    else
        log_info "Installing: $package"
        if brew install --cask "$package"; then
            log_success "Installed: $package"
            installed=$((installed + 1))
        else
            log_error "Failed to install: $package"
            failed=$((failed + 1))
        fi
    fi
done

log_info "Installed: $installed, Skipped: $skipped, Failed: $failed"
if (( failed > 0 )); then
  return 1
fi
log_success "Homebrew Cask installation completed"
