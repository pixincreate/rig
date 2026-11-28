#!/bin/bash

section "Logged setup failures"

setup_fixture_root=$(mktemp -d "${TMPDIR:-/tmp}/rig-setup-test.XXXXXX")
setup_fixture="$setup_fixture_root/tree with ' quote"
mkdir -p "$setup_fixture/unix/common/install" "$setup_fixture/unix/macos/install"
cp -R "$RIG_REPO/unix/common/helpers" "$setup_fixture/unix/common/"
cp -R "$RIG_REPO/unix/macos/install/helpers" "$setup_fixture/unix/macos/install/"
cat > "$setup_fixture/failing.sh" <<'EOF'
false
printf 'continued\n' > "$HOME/continued"
EOF

logged_failure_stops_work() (
  unset RIG_LOG_INITIALIZED
  # shellcheck disable=SC2016 # The worker shell expands these variables.
  env HOME="$setup_fixture" RIG_INSTALL="$setup_fixture/unix/macos/install" \
    RIG_INSTALL_LOG_FILE="$setup_fixture/install.log" "$BASH" -c '
    source "$1/unix/common/helpers/logging.sh"
    run_logged "$1/failing.sh"
  ' rig-test "$setup_fixture" > "$setup_fixture/output" 2>&1
  result=$?
  (( result == 1 )) && [[ ! -e "$setup_fixture/continued" ]] &&
    grep -q 'Command: false' "$setup_fixture/output"
)

assert_success "An intermediate macOS failure stops the worker" logged_failure_stops_work

section "Setup input errors"

for setup_platform in fedora macos; do
  mkdir -p "$setup_fixture/unix/$setup_platform/install"
  cp "$RIG_REPO/unix/$setup_platform/$setup_platform-setup" "$setup_fixture/unix/$setup_platform/"
  if [[ $setup_platform == "fedora" ]]; then
    cp -R "$RIG_REPO/unix/$setup_platform/install/helpers" "$setup_fixture/unix/$setup_platform/install/"
  fi
  cat > "$setup_fixture/unix/$setup_platform/install/success.sh" <<'EOF'
printf 'module ran\n' > "$HOME/module-ran"
EOF
  cat > "$setup_fixture/unix/$setup_platform/install/failure.sh" <<'EOF'
exit 7
EOF
  cat > "$setup_fixture/unix/$setup_platform/install/intermediate.sh" <<'EOF'
false
printf 'module ran\n' > "$HOME/module-ran"
EOF
  cat > "$setup_fixture/unix/$setup_platform/install/pipeline.sh" <<'EOF'
false | true
printf 'module ran\n' > "$HOME/module-ran"
EOF
  cat > "$setup_fixture/unix/$setup_platform/install/nested.sh" <<'EOF'
run_logged "$RIG_INSTALL/failure.sh"
printf 'module ran\n' > "$HOME/module-ran"
EOF
  cat > "$setup_fixture/unix/$setup_platform/install/interrupt.sh" <<'EOF'
kill -s INT "$$"
printf 'module ran\n' > "$HOME/module-ran"
EOF
  cat > "$setup_fixture/unix/$setup_platform/install/terminate.sh" <<'EOF'
kill -s TERM "$$"
printf 'module ran\n' > "$HOME/module-ran"
EOF
  mkdir -p "$setup_fixture/unix/$setup_platform/install/duplicate"
  cp "$setup_fixture/unix/$setup_platform/install/success.sh" \
    "$setup_fixture/unix/$setup_platform/install/duplicate/success.sh"
  printf '{}\n' > "$setup_fixture/unix/$setup_platform/config.json"
done

cat > "$setup_fixture/wait-child.sh" <<'EOF'
trap 'kill "$wait_pid" 2>/dev/null; wait "$wait_pid" 2>/dev/null; exit 0' TERM
sleep 30 &
wait_pid=$!
printf '%s\n' "$$" > "$HOME/wait-child-pid"
wait "$wait_pid"
EOF
for setup_platform in fedora macos; do
  cat > "$setup_fixture/unix/$setup_platform/install/wait.sh" <<'EOF'
"$BASH" "$HOME/wait-child.sh"
EOF
done

parent_termination_is_prompt() (
  local platform="$1" setup_pid child_pid attempt result stopped=false
  rm -f "$setup_fixture/wait-child-pid"
  env HOME="$setup_fixture" RIG_INSTALL_LOG_FILE="$setup_fixture/custom.log" \
    "$BASH" "$setup_fixture/unix/$platform/$platform-setup" --only wait \
    > "$setup_fixture/output" 2>&1 &
  setup_pid=$!
  for (( attempt=0; attempt < 100; attempt++ )); do
    [[ -s $setup_fixture/wait-child-pid ]] && break
    sleep 0.05
  done
  if [[ ! -s $setup_fixture/wait-child-pid ]]; then
    kill -KILL "$setup_pid" 2>/dev/null
    wait "$setup_pid" 2>/dev/null
    return 1
  fi
  child_pid=$(cat "$setup_fixture/wait-child-pid")
  kill -TERM "$setup_pid"
  for (( attempt=0; attempt < 20; attempt++ )); do
    if ! kill -0 "$setup_pid" 2>/dev/null; then
      stopped=true
      break
    fi
    sleep 0.05
  done
  kill -TERM "$child_pid" 2>/dev/null
  wait "$setup_pid" 2>/dev/null
  result=$?
  [[ $stopped == "true" ]] && (( result == 143 ))
)

for setup_platform in fedora macos; do
  assert_success "$setup_platform terminates before its foreground child finishes" \
    parent_termination_is_prompt "$setup_platform"
done

setup_exits_with() (
  local expected="$1" platform="$2"
  shift 2
  env HOME="$setup_fixture" RIG_INSTALL_LOG_FILE="$setup_fixture/custom.log" \
    "$BASH" "$setup_fixture/unix/$platform/$platform-setup" "$@" \
    > "$setup_fixture/output" 2>&1
  result=$?
  if (( result != expected )); then
    cat "$setup_fixture/output"
    return 1
  fi
)

for setup_platform in fedora macos; do
  assert_success "$setup_platform rejects a missing --only value with status 2" \
    setup_exits_with 2 "$setup_platform" --only
  assert_success "$setup_platform rejects an option used as a module name" \
    setup_exits_with 2 "$setup_platform" --only --help
  assert_success "$setup_platform rejects an empty module name" \
    setup_exits_with 2 "$setup_platform" --only ""
  assert_success "$setup_platform rejects an unknown option" \
    setup_exits_with 2 "$setup_platform" --unknown
  assert_success "$setup_platform rejects a missing module" \
    setup_exits_with 2 "$setup_platform" --only absent
  assert_success "$setup_platform rejects ambiguous module names" \
    setup_exits_with 2 "$setup_platform" --only success
  assert_success "$setup_platform displays help with status 0" \
    setup_exits_with 0 "$setup_platform" --help
done

configured_log_is_used() (
  rm -f "$setup_fixture/custom.log"
  setup_exits_with 0 "$1" --only duplicate/success || return 1
  [[ -s "$setup_fixture/custom.log" ]] && grep -q 'Completed:' "$setup_fixture/custom.log"
)

for setup_platform in fedora macos; do
  assert_success "$setup_platform uses the configured log path" configured_log_is_used "$setup_platform"
done

invalid_config_stops_work() (
  local platform="$1" invalid_json="$2" result
  rm -f "$setup_fixture/module-ran"
  printf '%s' "$invalid_json" > "$setup_fixture/unix/$platform/config.json"
  setup_exits_with 2 "$platform" --only duplicate/success
  result=$?
  printf '{}\n' > "$setup_fixture/unix/$platform/config.json"
  (( result == 0 )) && [[ ! -e "$setup_fixture/module-ran" ]]
)

worker_failure_is_reported() (
  local platform="$1" module="$2" expected="$3"
  rm -f "$setup_fixture/module-ran"
  setup_exits_with "$expected" "$platform" --only "$module" || return 1
  [[ ! -e "$setup_fixture/module-ran" ]] &&
    grep -Fq "$setup_fixture/custom.log" "$setup_fixture/output"
)

for setup_platform in fedora macos; do
  assert_success "$setup_platform rejects malformed JSON before executing work" \
    invalid_config_stops_work "$setup_platform" "{"
  assert_success "$setup_platform rejects an empty configuration" \
    invalid_config_stops_work "$setup_platform" ""
  assert_success "$setup_platform rejects a non-object configuration" \
    invalid_config_stops_work "$setup_platform" "[]"
  assert_success "$setup_platform rejects multiple JSON documents" \
    invalid_config_stops_work "$setup_platform" "{} {}"
  assert_success "$setup_platform maps explicit worker exit 7 to setup status 1" \
    worker_failure_is_reported "$setup_platform" failure 1
  assert_output_contains "$setup_platform retains native worker status 7 in the log" \
    "exit code: 7" cat "$setup_fixture/custom.log"
  assert_success "$setup_platform stops work after an intermediate failure" \
    worker_failure_is_reported "$setup_platform" intermediate 1
  assert_output_contains "$setup_platform records the original failed command" \
    "Command: false" cat "$setup_fixture/custom.log"
  assert_success "$setup_platform stops work after a pipeline failure" \
    worker_failure_is_reported "$setup_platform" pipeline 1
  assert_success "$setup_platform stops nested work after failure" \
    worker_failure_is_reported "$setup_platform" nested 1
  assert_output_contains "$setup_platform retains the nested worker status" \
    "exit code: 7" cat "$setup_fixture/custom.log"
  assert_success "$setup_platform preserves worker SIGINT as status 130" \
    worker_failure_is_reported "$setup_platform" interrupt 130
  assert_success "$setup_platform preserves worker SIGTERM as status 143" \
    worker_failure_is_reported "$setup_platform" terminate 143
done

mkdir -p "$setup_fixture/unix/fedora/install/config/hardware" "$setup_fixture/bin"
cp "$RIG_REPO/unix/fedora/install/config/hardware/all.sh" \
  "$setup_fixture/unix/fedora/install/config/hardware/"
cp "$setup_fixture/unix/fedora/install/interrupt.sh" \
  "$setup_fixture/unix/fedora/install/config/hardware/asus.sh"
cp "$setup_fixture/unix/fedora/install/success.sh" \
  "$setup_fixture/unix/fedora/install/config/hardware/nvidia.sh"
assert_success "The hardware wrapper preserves interruption status" \
  worker_failure_is_reported fedora config/hardware/all 130

cat > "$setup_fixture/bin/tee" <<'EOF'
#!/bin/bash
cat >/dev/null
exit 9
EOF
chmod +x "$setup_fixture/bin/tee"

tee_failure_is_reported() (
  PATH="$setup_fixture/bin:$PATH" setup_exits_with 1 "$1" --only duplicate/success || return 1
  grep -q 'tee status: 9; worker status: 0' "$setup_fixture/output"
)

log_failure_stops_work() (
  local result
  rm -f "$setup_fixture/custom.log" "$setup_fixture/module-ran"
  mkdir "$setup_fixture/custom.log"
  setup_exits_with 1 "$1" --only duplicate/success
  result=$?
  rmdir "$setup_fixture/custom.log"
  (( result == 0 )) && [[ ! -e "$setup_fixture/module-ran" ]] &&
    grep -q 'Cannot write setup log:' "$setup_fixture/output"
)

for setup_platform in fedora macos; do
  assert_success "$setup_platform fails if tee cannot record worker output" \
    tee_failure_is_reported "$setup_platform"
  assert_success "$setup_platform does not start work if the log is unavailable" \
    log_failure_stops_work "$setup_platform"
done

mkdir -p "$setup_fixture/unix/macos/install/packaging"
cp "$RIG_REPO/unix/macos/install/packaging/homebrew.sh" \
  "$setup_fixture/unix/macos/install/packaging/"
cat > "$setup_fixture/bin/curl" <<'EOF'
#!/bin/bash
printf 'printf "download executed\\n" > "$HOME/download-executed"\n'
exit 7
EOF
chmod +x "$setup_fixture/bin/curl"
ln -s "$(command -v jq)" "$setup_fixture/bin/jq"

failed_download_stops_work() (
  rm -f "$setup_fixture/bin/tee"
  PATH="$setup_fixture/bin:/usr/bin:/bin" setup_exits_with 1 macos --only packaging/homebrew || return 1
  [[ ! -e "$setup_fixture/download-executed" ]] &&
    grep -q 'command status: 7' "$setup_fixture/custom.log"
)

assert_success "A failed Homebrew download does not execute partial content" failed_download_stops_work

section "macOS package results"

mkdir -p "$setup_fixture/unix/macos/packages"
for package_module in brew cask; do
  cp "$RIG_REPO/unix/macos/install/packaging/$package_module.sh" \
    "$setup_fixture/unix/macos/install/packaging/"
done
cat > "$setup_fixture/bin/brew" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >> "$HOME/brew-arguments"
case "$1" in
  list) exit 1 ;;
  install) exit "${RIG_TEST_BREW_STATUS:-42}" ;;
esac
exit 1
EOF
chmod +x "$setup_fixture/bin/brew"

empty_package_list_succeeds() (
  local module="$1" contents="$2"
  rm -f "$setup_fixture/brew-arguments"
  printf '%s' "$contents" > "$setup_fixture/unix/macos/packages/$module.packages"
  PATH="$setup_fixture/bin:$PATH" setup_exits_with 0 macos --only "packaging/$module" || return 1
  [[ ! -e $setup_fixture/brew-arguments ]] &&
    grep -q 'packages to install' "$setup_fixture/output" &&
    ! grep -q '\[ERROR\]' "$setup_fixture/output"
)

for package_module in brew cask; do
  assert_success "$package_module accepts an empty list without errors or package commands" \
    empty_package_list_succeeds "$package_module" ""
  assert_success "$package_module accepts a comment-only list without errors or package commands" \
    empty_package_list_succeeds "$package_module" $'# No packages\n\n# Final comment'
done

package_failure_is_reported() (
  local module="$1"
  printf 'fixture-package' > "$setup_fixture/unix/macos/packages/$module.packages"
  PATH="$setup_fixture/bin:$PATH" setup_exits_with 1 macos --only "packaging/$module" || return 1
  grep -q 'Failed: 1' "$setup_fixture/output" &&
    ! grep -q '\[SUCCESS\]' "$setup_fixture/output"
)

final_package_is_installed() (
  local module="$1"
  rm -f "$setup_fixture/brew-arguments"
  printf 'fixture-package' > "$setup_fixture/unix/macos/packages/$module.packages"
  PATH="$setup_fixture/bin:$PATH" RIG_TEST_BREW_STATUS=0 \
    setup_exits_with 0 macos --only "packaging/$module" || return 1
  grep -q 'install.*fixture-package$' "$setup_fixture/brew-arguments" &&
    grep -q 'Installed: 1, Skipped: 0, Failed: 0' "$setup_fixture/output"
)

for package_module in brew cask; do
  assert_success "$package_module reports a failed installation as setup status 1 without success" \
    package_failure_is_reported "$package_module"
  assert_success "$package_module installs a final package without a newline" \
    final_package_is_installed "$package_module"
done

mkdir -p "$setup_fixture/unix/common/libexec"
cp "$RIG_REPO/unix/common/libexec/rig-reset" "$setup_fixture/unix/common/libexec/"

reset_runs_module() (
  local platform="$1" result
  unset RIG_INSTALL RIG_LOG_INITIALIZED
  rm -f "$setup_fixture/module-ran"
  env HOME="$setup_fixture" RIG_PLATFORM="$platform" \
    RIG_INSTALL_LOG_FILE="$setup_fixture/custom.log" "$BASH" \
    "$setup_fixture/unix/common/libexec/rig-reset" directories > "$setup_fixture/output" 2>&1
  result=$?
  (( result == 0 )) && grep -q 'module ran' "$setup_fixture/module-ran"
)

for setup_platform in fedora macos; do
  mkdir -p "$setup_fixture/unix/$setup_platform/install/dotfiles"
  cp "$setup_fixture/unix/$setup_platform/install/success.sh" \
    "$setup_fixture/unix/$setup_platform/install/dotfiles/directories.sh"
  assert_success "$setup_platform reset executes its module without inherited setup variables" \
    reset_runs_module "$setup_platform"
done

rm -rf "$setup_fixture_root"
