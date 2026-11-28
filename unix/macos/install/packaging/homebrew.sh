#!/bin/bash
# Homebrew installation and setup for macOS

echo "Setting up Homebrew"

# Check if Homebrew is already installed
if command -v brew &>/dev/null; then
    log_info "Homebrew already installed"
    brew update
    log_success "Homebrew updated"
    return 0
fi

log_info "Installing Homebrew"

# Install Homebrew
homebrew_installer=$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)
/bin/bash -c "$homebrew_installer"

# Add Homebrew to PATH
if [[ -f /opt/homebrew/bin/brew ]]; then
    # Apple Silicon
    homebrew_env=$(/opt/homebrew/bin/brew shellenv)
    eval "$homebrew_env"
elif [[ -f /usr/local/bin/brew ]]; then
    # Intel Mac
    homebrew_env=$(/usr/local/bin/brew shellenv)
    eval "$homebrew_env"
fi

# Disable analytics
brew analytics off

log_success "Homebrew installation completed"
