#!/bin/bash

log_info "Installing KDE Plasma configuration"

KDE_CONFIG_DIR="$RIG_INSTALL/config/kde"

if [[ ! -d "$KDE_CONFIG_DIR" ]]; then
  log_warning "KDE config directory not found: $KDE_CONFIG_DIR"
  return 0
fi

if [[ ! -d "$HOME/.config" ]]; then
  log_warning "$HOME/.config directory not found"
  return 0
fi

# KDE rewrites these files at runtime. Keep the repo copy as a template
# and preserve the live copy so runtime changes do not dirty the repo.
COPIED_FILES=("kdeglobals" "kglobalshortcutsrc")

is_copied_file() {
  local filename="$1"
  local copied_file

  for copied_file in "${COPIED_FILES[@]}"; do
    [[ $filename == "$copied_file" ]] && return 0
  done

  return 1
}

install_copied_file() {
  local file="$1"
  local filename="$2"
  local target="$HOME/.config/$filename"

  if [[ -L "$target" ]]; then
    if [[ $(readlink "$target") == "$file" ]]; then
      rm "$target"
      cp "$file" "$target"
      log_info "Copied: $filename"
    else
      log_warning "Skipping copied file with unknown symlink: $filename"
    fi
  elif [[ -f "$target" ]]; then
    log_info "Preserved existing: $filename"
  else
    cp "$file" "$target"
    log_info "Copied: $filename"
  fi
}

for file in "$KDE_CONFIG_DIR"/*; do
  [[ -f "$file" ]] || continue

  filename=$(basename "$file")
  target="$HOME/.config/$filename"

  if is_copied_file "$filename"; then
    install_copied_file "$file" "$filename"
    continue
  fi

  if [[ -L "$target" ]]; then
    current_target=$(readlink "$target")
    if [[ $current_target == "$file" ]]; then
      continue
    fi
    log_info "Updating symlink: $filename"
    ln -sf "$file" "$target"
  elif [[ -f "$target" ]]; then
    log_info "Backing up existing: $filename → ${filename}.bak"
    cp "$target" "${target}.bak"
    ln -sf "$file" "$target"
    log_info "Symlinked: $filename"
  else
    ln -sf "$file" "$target"
    log_info "Symlinked: $filename"
  fi
done

log_success "KDE configuration installed (templates copied, static config symlinked)"
