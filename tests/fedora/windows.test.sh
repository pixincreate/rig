#!/bin/bash

section "Windows VM command"

assert_bash_syntax "rig-windows" "$RIG_REPO/unix/fedora/libexec/rig-windows"

windows_fixture=$(mktemp -d "${TMPDIR:-/tmp}/rig-windows-test.XXXXXX")
mkdir -p "$windows_fixture/repo/unix/fedora/libexec" "$windows_fixture/home"
cp "$RIG_REPO/unix/fedora/libexec/rig-windows" \
  "$windows_fixture/repo/unix/fedora/libexec/rig-windows"
chmod +x "$windows_fixture/repo/unix/fedora/libexec/rig-windows"

windows_config() {
  cat > "$windows_fixture/repo/unix/fedora/config.json" <<'JSON'
{
  "windows": {
    "version": "11",
    "ram_size": "4G",
    "cpu_cores": 4,
    "disk_size": "64G",
    "username": "pix",
    "vmx": false,
    "shared": true,
    "protect": false
  }
}
JSON
}

windows_set() {
  jq "$1" "$windows_fixture/repo/unix/fedora/config.json" > "$windows_fixture/config.new"
  mv "$windows_fixture/config.new" "$windows_fixture/repo/unix/fedora/config.json"
}

windows_run() {
  env -u RIG_PATH -u RIG_PLATFORM \
    HOME="$windows_fixture/home" \
    XDG_DATA_HOME="$windows_fixture/home/.local/share" \
    RIG_WINDOWS_SHARED="$windows_fixture/home/Windows" \
    "$windows_fixture/repo/unix/fedora/libexec/rig-windows" "$@"
}

windows_config

assert_output_contains "Dry run binds the console to localhost" \
  "127.0.0.1:8006:8006" windows_run install --dry-run
assert_output_contains "Dry run binds RDP to localhost" \
  "127.0.0.1:3389:3389/tcp" windows_run install --dry-run
assert_output_contains "Dry run applies the SELinux label to the disk" \
  "./storage:/storage:Z" windows_run install --dry-run
assert_output_contains "Dry run mounts the shared folder" \
  ":/shared:Z" windows_run install --dry-run
assert_output_contains "Dry run disables autostart" \
  'restart: "no"' windows_run install --dry-run
assert_output_contains "Dry run disables the console password" \
  'PROTECT: "N"' windows_run install --dry-run
assert_output_contains "Dry run creates a local Windows account" \
  'USERNAME: "pix"' windows_run install --dry-run
assert_output_not_contains "Dry run does not expose ports on all interfaces" \
  "0.0.0.0" windows_run install --dry-run
assert_failure "Dry run writes no VM data" \
  test -e "$windows_fixture/home/.local/share/rig/windows"

windows_set '.windows.shared = false'
assert_output_not_contains "The shared mount is absent when disabled" \
  ":/shared:Z" windows_run install --dry-run

windows_config
windows_set '.windows.vmx = true'
assert_output_contains "VMX exposes virtualization to the guest" \
  'VMX: "Y"' windows_run install --dry-run

windows_config
windows_set '.windows.ram_size = "4GB"'
assert_failure "Invalid RAM is rejected" windows_run install --dry-run

windows_config
windows_set '.windows.cpu_cores = 0'
assert_failure "Zero CPU cores are rejected" windows_run install --dry-run

windows_config
windows_set '.windows.username = "bad user"'
assert_failure "Invalid username is rejected" windows_run install --dry-run

windows_config
assert_output_contains "Status reports a missing install" \
  "not installed" windows_run status

mkdir -p "$windows_fixture/home/.local/share/rig/windows"
printf 'secret\n' > "$windows_fixture/home/.local/share/rig/windows/password"
assert_output_contains "Credentials prints the stored password" \
  "Password: secret" windows_run credentials

printf '{bad json\n' > "$windows_fixture/repo/unix/fedora/config.json"
assert_failure "Malformed config is rejected" windows_run install --dry-run

assert_failure "Unknown subcommand fails" windows_run bogus
