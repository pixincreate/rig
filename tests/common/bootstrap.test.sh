#!/bin/bash

section "Bootstrap exit codes"

bootstrap_fixture=$(mktemp -d "${TMPDIR:-/tmp}/rig-bootstrap-test.XXXXXX")
mkdir -p "$bootstrap_fixture/bin" "$bootstrap_fixture/dotfiles"
mkdir -p "$bootstrap_fixture/rig/unix/macos"
cp "$RIG_REPO/unix/setup" "$bootstrap_fixture/setup"
cat > "$bootstrap_fixture/bin/git" <<'EOF'
#!/bin/bash
exit "${RIG_TEST_GIT_STATUS:-0}"
EOF
cat > "$bootstrap_fixture/bin/clear" <<'EOF'
#!/bin/bash
exit 0
EOF
cat > "$bootstrap_fixture/rig/unix/macos/macos-setup" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" > "$HOME/platform-arguments"
exit "${RIG_TEST_PLATFORM_STATUS:-0}"
EOF
chmod +x "$bootstrap_fixture/bin/"* "$bootstrap_fixture/rig/unix/macos/macos-setup"

bootstrap_exits_with() (
  local expected="$1" git_status="$2" platform_status="$3"
  shift 3
  rm -f "$bootstrap_fixture/platform-arguments"
  env HOME="$bootstrap_fixture" PATH="$bootstrap_fixture/bin:/usr/bin:/bin" \
    OSTYPE=darwin RIG_PATH="$bootstrap_fixture/rig" DOTFILES_PATH="$bootstrap_fixture/dotfiles" \
    RIG_TEST_GIT_STATUS="$git_status" RIG_TEST_PLATFORM_STATUS="$platform_status" \
    "$BASH" "$bootstrap_fixture/setup" "$@" > "$bootstrap_fixture/output" 2>&1
  result=$?
  (( result == expected ))
)

assert_success "Bootstrap maps a repository exit 7 to setup status 1" bootstrap_exits_with 1 7 0
assert_failure "A repository failure does not execute platform setup" \
  test -e "$bootstrap_fixture/platform-arguments"
assert_output_contains "Bootstrap reports the original repository status" \
  "command status: 7" cat "$bootstrap_fixture/output"
assert_success "Bootstrap forwards platform usage status 2" bootstrap_exits_with 2 0 2 --only missing
assert_output_eq "Bootstrap forwards module arguments" \
  $'--only\nmissing' cat "$bootstrap_fixture/platform-arguments"
assert_success "Bootstrap preserves interruption status 130" bootstrap_exits_with 130 0 130
assert_success "Bootstrap preserves termination status 143" bootstrap_exits_with 143 0 143
assert_success "Bootstrap preserves success status 0" bootstrap_exits_with 0 0 0

missing_platform_is_reported() (
  local result
  mv "$bootstrap_fixture/rig/unix/macos/macos-setup" "$bootstrap_fixture/platform.saved"
  bootstrap_exits_with 1 0 0
  result=$?
  mv "$bootstrap_fixture/platform.saved" "$bootstrap_fixture/rig/unix/macos/macos-setup"
  (( result == 0 )) && [[ ! -e $bootstrap_fixture/platform-arguments ]] &&
    grep -q 'Bootstrap failed (status: 1;' "$bootstrap_fixture/output" &&
    grep -q 'Command: exec' "$bootstrap_fixture/output"
)

non_executable_platform_is_reported() (
  local result
  chmod -x "$bootstrap_fixture/rig/unix/macos/macos-setup"
  bootstrap_exits_with 1 0 0
  result=$?
  chmod +x "$bootstrap_fixture/rig/unix/macos/macos-setup"
  (( result == 0 )) && [[ ! -e $bootstrap_fixture/platform-arguments ]] &&
    grep -q 'Bootstrap failed (status: 1;' "$bootstrap_fixture/output" &&
    grep -q 'Command: exec' "$bootstrap_fixture/output"
)

assert_success "Bootstrap maps a missing platform executable to status 1 with diagnostics" \
  missing_platform_is_reported
assert_success "Bootstrap maps a non-executable platform script to status 1 with diagnostics" \
  non_executable_platform_is_reported

rm -rf "$bootstrap_fixture"
