#!/bin/bash

section "Web app removal paths"

webapp_fixture=$(mktemp -d "${TMPDIR:-/tmp}/rig-webapp-test.XXXXXX")
mkdir -p "$webapp_fixture/bin"
# Use Fedora's GNU tool behavior when this suite runs on macOS.
if command -v gsed >/dev/null 2>&1; then
  ln -s "$(command -v gsed)" "$webapp_fixture/bin/sed"
fi
for webapp_cache_command in update-desktop-database gtk-update-icon-cache; do
  cat > "$webapp_fixture/bin/$webapp_cache_command" <<'EOF'
#!/bin/bash
exit 0
EOF
  chmod +x "$webapp_fixture/bin/$webapp_cache_command"
done
cat > "$webapp_fixture/launcher" <<'EOF'
[Desktop Entry]
Type=Application
Name=SafeApp
Exec=rig-launch-webapp https://example.test
EOF

webapp_run() {
  local home="$1" action="$2"
  shift 2
  env HOME="$home" PATH="$webapp_fixture/bin:$PATH" \
    RIG_TEST_WEBAPP_FIXTURE="$webapp_fixture" \
    RIG_TEST_WEBAPP_RESPONSE="${webapp_response:-valid}" \
    RIG_TEST_WEBAPP_FAILURE="${webapp_failure:-}" "$BASH" \
    "$RIG_REPO/unix/fedora/libexec/rig-webapp-$action" "$@" \
    > "$webapp_fixture/output" 2>&1
}

webapp_remove_rejects_traversal() (
  local home="$webapp_fixture/removal home with ' quote"
  local desktop_dir="$home/.local/share/applications"
  local icon_dir="$home/.local/share/icons/hicolor/256x256/apps"
  local old_icon_dir="$desktop_dir/icons" result path name="../keep"
  local selection="${1:-arguments}"
  local -a paths=(
    "$desktop_dir/../keep.desktop" "$icon_dir/../keep.png" "$old_icon_dir/../keep.png"
    "$desktop_dir/SafeApp.desktop" "$icon_dir/safeapp.png" "$icon_dir/SafeApp.png"
    "$old_icon_dir/SafeApp.png"
  )
  mkdir -p "$desktop_dir/inside" "$icon_dir/inside" "$old_icon_dir/inside"
  for path in "${paths[@]}"; do
    cp "$webapp_fixture/launcher" "$path"
  done

  case "$selection" in
    embedded) name="inside/../../keep" ;;
    absolute) name="$home/keep" ;;
  esac
  case "$selection" in
    interactive) printf 'SafeApp ../keep\n' | webapp_run "$home" remove ;;
    batch) webapp_run "$home" remove SafeApp "$name" ;;
    *) webapp_run "$home" remove "$name" ;;
  esac
  result=$?

  (( result != 0 )) || return 1
  for path in "${paths[@]}"; do
    cmp -s "$webapp_fixture/launcher" "$path" || return 1
  done
)

assert_success "Removal rejects traversal without changing files outside its directories" \
  webapp_remove_rejects_traversal
assert_success "Removal rejects embedded traversal" webapp_remove_rejects_traversal embedded
assert_success "Removal rejects absolute paths" webapp_remove_rejects_traversal absolute
assert_success "Removal validates the whole batch before deleting files" \
  webapp_remove_rejects_traversal batch
assert_success "Interactive removal validates the whole selection before deleting files" \
  webapp_remove_rejects_traversal interactive

webapp_remove_valid_name() (
  local selection="$1" home="$webapp_fixture/valid removal"
  local name="My App's + Notes" normalized="my-app-s-notes"
  local desktop_dir="$home/.local/share/applications"
  local icon_dir="$home/.local/share/icons/hicolor/256x256/apps"
  local old_icon_dir="$desktop_dir/icons" path
  local -a custom_exec=()
  [[ $selection == "legacy" ]] && custom_exec=("/usr/bin/firefox")
  webapp_run "$home" install "$name" https://example.test web-browser "${custom_exec[@]}" || return 1
  mkdir -p "$icon_dir" "$old_icon_dir"
  for path in "$icon_dir/$normalized.png" "$icon_dir/$name.png" "$old_icon_dir/$name.png"; do
    cp "$webapp_fixture/launcher" "$path"
  done

  if [[ $selection == "all" ]]; then
    printf 'all\n' | webapp_run "$home" remove || return 1
  else
    webapp_run "$home" remove "$name" || return 1
  fi
  for path in "$desktop_dir/$name.desktop" "$icon_dir/$normalized.png" \
    "$icon_dir/$name.png" "$old_icon_dir/$name.png"; do
    [[ ! -e $path ]] || return 1
  done
)

assert_success "Removal handles indexed names with spaces, case, and punctuation" \
  webapp_remove_valid_name indexed
assert_success "Removal retains legacy launcher and icon cleanup" webapp_remove_valid_name legacy
assert_success "Interactive all removes names that contain spaces" webapp_remove_valid_name all

section "Web app icon downloads"

printf '%s' \
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO6X9WQAAAAASUVORK5CYII=' |
  base64 -d > "$webapp_fixture/icon.png"
cat "$webapp_fixture/icon.png" > "$webapp_fixture/old-icon.png"
printf 'Previous icon.\n' >> "$webapp_fixture/old-icon.png"
for webapp_tool in mktemp file chmod mv; do
  webapp_real_tool=$(command -v "g$webapp_tool" || command -v "$webapp_tool")
  {
    printf '#!/bin/bash\nreal_tool=%q\n' "$webapp_real_tool"
    cat <<'EOF'
if [[ ${RIG_TEST_WEBAPP_FAILURE:-} == "${0##*/}" ]]; then
  [[ ${0##*/} != "file" ]] || printf 'image/png\n'
  exit 9
fi
exec "$real_tool" "$@"
EOF
  } > "$webapp_fixture/bin/$webapp_tool"
  chmod +x "$webapp_fixture/bin/$webapp_tool"
done
cat > "$webapp_fixture/bin/curl" <<'EOF'
#!/bin/bash
destination=""
while (( $# > 0 )); do
  case "$1" in
    -o) destination="$2"; shift 2 ;;
    *) shift ;;
  esac
done
if [[ -z $destination ]]; then
  printf '<link rel="apple-touch-icon" href="/icon.png">\n'
  exit 0
fi
response="$RIG_TEST_WEBAPP_RESPONSE"
if [[ $response == "fallback" ]]; then
  count=0
  [[ ! -f $HOME/download-count ]] || read -r count < "$HOME/download-count"
  (( count += 1 ))
  printf '%s\n' "$count" > "$HOME/download-count"
  if (( count == 1 )); then response="partial"; else response="valid"; fi
fi
result=0
case "$response" in
  partial | all-fallback-fail)
    printf 'Partial download.\n' > "$destination" || exit 23
    result=22
    ;;
  empty) : > "$destination" || exit 23 ;;
  nonimage) printf '<html>Not an image.</html>\n' > "$destination" || exit 23 ;;
  valid) cp "$RIG_TEST_WEBAPP_FIXTURE/icon.png" "$destination" || exit 23 ;;
  *) exit 1 ;;
esac
if [[ -f $HOME/previous-icon.png ]] &&
  ! cmp -s "$HOME/previous-icon.png" "$HOME/.local/share/icons/hicolor/256x256/apps/fixture-app.png"; then
  : > "$HOME/icon-changed-before-validation"
fi
exit "$result"
EOF
chmod +x "$webapp_fixture/bin/curl"

webapp_failed_download_preserves_files() (
  local webapp_response="${1:-partial}" webapp_failure="${2:-}" existing="${3:-yes}"
  local home="$webapp_fixture/failed download with ' quote-$webapp_response-$webapp_failure-$existing"
  local icon_dir="$home/.local/share/icons/hicolor/256x256/apps"
  local desktop_dir="$home/.local/share/applications" result icon_ref="https://example.test/icon.png"
  mkdir -p "$icon_dir" "$desktop_dir"
  if [[ $existing == "yes" ]]; then
    cp "$webapp_fixture/old-icon.png" "$icon_dir/fixture-app.png"
    cp "$webapp_fixture/launcher" "$desktop_dir/Fixture App.desktop"
  fi
  [[ $webapp_response != "all-fallback-fail" ]] || icon_ref=""
  webapp_run "$home" install "Fixture App" https://example.test "$icon_ref"
  result=$?
  (( result != 0 )) || return 1
  if [[ $existing == "yes" ]]; then
    cmp -s "$webapp_fixture/old-icon.png" "$icon_dir/fixture-app.png" &&
      cmp -s "$webapp_fixture/launcher" "$desktop_dir/Fixture App.desktop" || return 1
  else
    [[ ! -e $icon_dir/fixture-app.png && ! -e "$desktop_dir/Fixture App.desktop" ]] || return 1
  fi
  [[ -z $(find "$icon_dir" -mindepth 1 -maxdepth 1 ! -name fixture-app.png -print -quit) ]]
)

for webapp_response in partial empty nonimage; do
  assert_success "Failed icon download ($webapp_response) preserves the existing icon and launcher" \
    webapp_failed_download_preserves_files "$webapp_response"
  assert_success "Failed icon download ($webapp_response) leaves no new icon or launcher" \
    webapp_failed_download_preserves_files "$webapp_response" "" no
done
for webapp_failure in mktemp file chmod mv; do
  assert_success "A failed $webapp_failure operation preserves the existing icon and launcher" \
    webapp_failed_download_preserves_files valid "$webapp_failure"
done
assert_success "Exhausted icon fallbacks preserve the existing icon and launcher" \
  webapp_failed_download_preserves_files all-fallback-fail

webapp_successful_download_is_atomic() (
  local webapp_response="$1" webapp_failure=""
  local home="$webapp_fixture/successful download with ' quote-$webapp_response"
  local icon_dir="$home/.local/share/icons/hicolor/256x256/apps"
  local desktop_dir="$home/.local/share/applications" mode icon_ref="https://example.test/icon.png"
  mkdir -p "$icon_dir" "$desktop_dir"
  cp "$webapp_fixture/old-icon.png" "$icon_dir/fixture-app.png"
  cp "$webapp_fixture/old-icon.png" "$home/previous-icon.png"
  [[ $webapp_response != "fallback" ]] || icon_ref=""
  webapp_run "$home" install "Fixture App" https://example.test "$icon_ref" || return 1
  mode=$(stat -c '%a' "$icon_dir/fixture-app.png" 2>/dev/null ||
    stat -f '%Lp' "$icon_dir/fixture-app.png") || return 1
  cmp -s "$webapp_fixture/icon.png" "$icon_dir/fixture-app.png" &&
    [[ $mode == "644" && ! -e $home/icon-changed-before-validation ]] &&
    grep -qx 'Name=Fixture App' "$desktop_dir/Fixture App.desktop" &&
    grep -qx 'Icon=fixture-app' "$desktop_dir/Fixture App.desktop" &&
    [[ -z $(find "$icon_dir" -mindepth 1 -maxdepth 1 ! -name fixture-app.png -print -quit) ]]
)

assert_success "A validated icon replaces the old icon atomically with readable permissions" \
  webapp_successful_download_is_atomic valid
assert_success "A successful later icon fallback replaces the old icon atomically" \
  webapp_successful_download_is_atomic fallback

webapp_download_rejects_directory() (
  local home="$webapp_fixture/directory destination" webapp_response="valid" webapp_failure=""
  local icon_dir="$home/.local/share/icons/hicolor/256x256/apps"
  local desktop_dir="$home/.local/share/applications" result
  mkdir -p "$icon_dir/fixture-app.png" "$desktop_dir"
  cp "$webapp_fixture/launcher" "$icon_dir/fixture-app.png/keep"
  cp "$webapp_fixture/launcher" "$desktop_dir/Fixture App.desktop"
  webapp_run "$home" install "Fixture App" https://example.test https://example.test/icon.png
  result=$?
  (( result != 0 )) &&
    cmp -s "$webapp_fixture/launcher" "$icon_dir/fixture-app.png/keep" &&
    cmp -s "$webapp_fixture/launcher" "$desktop_dir/Fixture App.desktop" &&
    [[ -z $(find "$icon_dir/fixture-app.png" -mindepth 1 ! -name keep -print -quit) ]] &&
    [[ -z $(find "$icon_dir" -mindepth 1 -maxdepth 1 ! -name fixture-app.png -print -quit) ]]
)

assert_success "An icon download does not publish its temporary file inside a destination directory" \
  webapp_download_rejects_directory

rm -rf "$webapp_fixture"
