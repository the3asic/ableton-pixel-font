#!/bin/bash

set -Eeuo pipefail

FONT_FILES=(
  "AbletonSans-Light.ttf"
  "AbletonSansSmall-Bold.ttf"
  "AbletonSansSmall-Regular.ttf"
  "AbletonSansSmall-RegularItalic.ttf"
)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_DIR="$SCRIPT_DIR/fonts"
HASH_FILE="$SOURCE_DIR/SHA256SUMS"
BACKUP_ROOT="${HOME}/Library/Application Support/Ableton Pixel Font/Backups"
ACTION=""
EXPLICIT_APP=""
INCLUDE_BETA=0
INSTALL_ALL=0
ASSUME_YES=0
DRY_RUN=0
NO_PAUSE=0
NEED_SUDO=0
TRANSACTION_ACTIVE=0
ROLLBACK_FONT_DIR=""
ROLLBACK_SIGNATURE_DIR=""
CURRENT_APP=""
CURRENT_LOCK_DIR=""

usage() {
  cat <<'EOF'
Ableton Pixel Font installer for macOS

Usage:
  ./install-macos.command [options]

Options:
  --app PATH          Install into one exact Ableton Live .app
  --all               Install into all discovered stable Live versions
  --include-beta      Include Live Beta in discovery
  --restore           Restore the latest pre-install font snapshot
  --install           Install the pixel font (default)
  --backup-root PATH  Override the external backup directory
  --dry-run           Show what would change without writing anything
  --yes               Skip confirmation prompts
  --no-pause          Do not pause before closing an interactive window
  -h, --help          Show this help
EOF
}

log() { printf '%s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

remove_tree() {
  [[ -n "$1" && -d "$1" ]] || return 0
  find "$1" -depth -delete 2>/dev/null || true
}

release_lock() {
  if [[ -n "$CURRENT_LOCK_DIR" && -d "$CURRENT_LOCK_DIR" ]]; then
    remove_tree "$CURRENT_LOCK_DIR"
  fi
  CURRENT_LOCK_DIR=""
}

on_exit() {
  local status=$?
  release_lock
  if [[ "$NO_PAUSE" -eq 0 && -t 0 ]]; then
    printf '\nPress Return to close...'
    IFS= read -r _ || true
  fi
  return "$status"
}
trap on_exit EXIT

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app) [[ $# -ge 2 ]] || die "--app needs a path"; EXPLICIT_APP="$2"; shift 2 ;;
    --all) INSTALL_ALL=1; shift ;;
    --include-beta) INCLUDE_BETA=1; shift ;;
    --restore) ACTION="restore"; shift ;;
    --install) ACTION="install"; shift ;;
    --backup-root) [[ $# -ge 2 ]] || die "--backup-root needs a path"; BACKUP_ROOT="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --yes) ASSUME_YES=1; shift ;;
    --no-pause) NO_PAUSE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown option: $1" ;;
  esac
done

[[ "$(uname -s)" == "Darwin" ]] || die "This installer only runs on macOS."

hash_file() {
  shasum -a 256 "$1" | awk '{print tolower($1)}'
}

expected_hash() {
  local name="$1"
  awk -v wanted="$name" '$2 == wanted || $2 == "*" wanted { print tolower($1); exit }' "$HASH_FILE"
}

verify_source_fonts() {
  [[ -d "$SOURCE_DIR" ]] || die "Missing fonts directory. Extract the whole ZIP before running the installer."
  [[ -f "$HASH_FILE" && ! -L "$HASH_FILE" ]] || die "Missing fonts/SHA256SUMS. Extract the whole ZIP before running the installer."

  local name expected actual
  for name in "${FONT_FILES[@]}"; do
    [[ -f "$SOURCE_DIR/$name" && ! -L "$SOURCE_DIR/$name" ]] || die "Missing or unsafe source font: $name"
    expected="$(expected_hash "$name")"
    [[ -n "$expected" ]] || die "No checksum for $name in fonts/SHA256SUMS"
    actual="$(hash_file "$SOURCE_DIR/$name")"
    [[ "$actual" == "$expected" ]] || die "Source font checksum failed: $name"
  done
}

plist_value() {
  local file="$1" key="$2"
  plutil -extract "$key" raw "$file" 2>/dev/null || true
}

is_valid_app() {
  local app="$1" fonts="$1/Contents/App-Resources/Fonts" name
  [[ -d "$app" && "$app" == *.app ]] || return 1
  [[ "$(plist_value "$app/Contents/Info.plist" CFBundleIdentifier)" == "com.ableton.live" ]] || return 1
  [[ -f "$app/Contents/MacOS/Live" ]] || return 1
  [[ -d "$fonts" ]] || return 1
  for name in "${FONT_FILES[@]}"; do
    [[ -f "$fonts/$name" && ! -L "$fonts/$name" ]] || return 1
  done
}

app_variant() {
  local app="$1" value
  value="$(plist_value "$app/Contents/Resources/Installation.cfg" variant)"
  if [[ -n "$value" ]]; then
    printf '%s\n' "$value"
  elif [[ "$app" == *[Bb]eta* ]] || [[ "$(plist_value "$app/Contents/Info.plist" CFBundleShortVersionString)" =~ b[0-9]+ ]]; then
    printf 'Beta\n'
  else
    printf 'Unknown\n'
  fi
}

app_version() {
  plist_value "$1/Contents/Info.plist" CFBundleShortVersionString
}

is_beta_app() {
  [[ "$(app_variant "$1")" == "Beta" ]]
}

CANDIDATES=()
add_candidate() {
  local candidate="$1" existing
  is_valid_app "$candidate" || return 0
  if [[ "$INCLUDE_BETA" -eq 0 ]] && is_beta_app "$candidate"; then
    return 0
  fi
  for existing in "${CANDIDATES[@]:-}"; do
    [[ "$existing" == "$candidate" ]] && return 0
  done
  CANDIDATES+=("$candidate")
}

discover_apps() {
  local root app
  if [[ -n "$EXPLICIT_APP" ]]; then
    [[ "$EXPLICIT_APP" == /* ]] || EXPLICIT_APP="$(cd "$(dirname "$EXPLICIT_APP")" && pwd)/$(basename "$EXPLICIT_APP")"
    is_valid_app "$EXPLICIT_APP" || die "Not a supported Ableton Live app: $EXPLICIT_APP"
    if [[ "$INCLUDE_BETA" -eq 0 ]] && is_beta_app "$EXPLICIT_APP"; then
      die "The selected app is Live Beta. Re-run with --include-beta to modify it explicitly."
    fi
    CANDIDATES=("$EXPLICIT_APP")
    return
  fi

  for root in /Applications "$HOME/Applications"; do
    [[ -d "$root" ]] || continue
    for app in "$root"/*.app; do
      [[ -e "$app" ]] || continue
      add_candidate "$app"
    done
  done
}

print_candidate() {
  local app="$1"
  printf '%s | %s | %s\n' "$(basename "$app")" "$(app_version "$app")" "$(app_variant "$app")"
}

TARGETS=()
choose_targets() {
  local count="${#CANDIDATES[@]}" i answer
  [[ "$count" -gt 0 ]] || die "No supported Ableton Live installation found. Use --app with its exact path."

  if [[ -n "$EXPLICIT_APP" || "$INSTALL_ALL" -eq 1 || "$count" -eq 1 ]]; then
    if [[ "$INSTALL_ALL" -eq 1 ]]; then
      TARGETS=("${CANDIDATES[@]}")
    else
      TARGETS=("${CANDIDATES[0]}")
    fi
    return
  fi

  [[ "$ASSUME_YES" -eq 0 ]] || die "Multiple Live installations found. Use --app PATH or --all with --yes."
  log "Found multiple Ableton Live installations:"
  for ((i=0; i<count; i++)); do
    printf '  %d) ' "$((i + 1))"
    print_candidate "${CANDIDATES[$i]}"
  done
  printf '  a) All listed versions\n'
  printf 'Choose one [1-%d/a]: ' "$count"
  IFS= read -r answer
  if [[ "$answer" == "a" || "$answer" == "A" ]]; then
    TARGETS=("${CANDIDATES[@]}")
  elif [[ "$answer" =~ ^[0-9]+$ ]] && (( answer >= 1 && answer <= count )); then
    TARGETS=("${CANDIDATES[$((answer - 1))]}")
  else
    die "Invalid selection."
  fi
}

choose_action() {
  [[ -n "$ACTION" ]] && return
  if [[ "$ASSUME_YES" -eq 1 ]]; then
    ACTION="install"
    return
  fi
  printf '1) Install/update pixel font\n2) Restore latest pre-install fonts\nChoose [1]: '
  local answer
  IFS= read -r answer
  case "$answer" in
    ""|1) ACTION="install" ;;
    2) ACTION="restore" ;;
    *) die "Invalid selection." ;;
  esac
}

assert_live_closed() {
  if pgrep -x Live >/dev/null 2>&1; then
    die "Ableton Live is running. Quit every Live version completely, then run this installer again."
  fi
}

target_key() {
  printf '%s' "$1" | shasum -a 256 | awk '{print $1}'
}

font_hash_lines() {
  local dir="$1" name
  for name in "${FONT_FILES[@]}"; do
    printf '%s  %s\n' "$(hash_file "$dir/$name")" "$name"
  done
}

font_set_hash() {
  font_hash_lines "$1" | shasum -a 256 | awk '{print $1}'
}

source_match_count() {
  local dir="$1" name count=0
  for name in "${FONT_FILES[@]}"; do
    [[ "$(hash_file "$dir/$name")" == "$(expected_hash "$name")" ]] && count=$((count + 1))
  done
  printf '%d\n' "$count"
}

find_existing_snapshot() {
  local target_dir="$1" content_hash="$2" dir recorded
  [[ -d "$target_dir" ]] || return 0
  for dir in "$target_dir"/*; do
    [[ -d "$dir" && -f "$dir/.complete" && -f "$dir/content-hash.txt" ]] || continue
    recorded="$(tr -d '\r\n' < "$dir/content-hash.txt")"
    if [[ "$recorded" == "$content_hash" ]]; then
      printf '%s\n' "$dir"
      return 0
    fi
  done
}

write_last_snapshot() {
  local target_dir="$1" snapshot="$2" temp
  temp="$target_dir/.last-snapshot.$$.tmp"
  printf '%s\n' "$(basename "$snapshot")" > "$temp"
  mv -f "$temp" "$target_dir/last-snapshot"
}

create_snapshot() {
  local app="$1" fonts
  fonts="$app/Contents/App-Resources/Fonts"
  local key target_dir content_hash existing timestamp final temp name
  key="$(target_key "$app")"
  target_dir="$BACKUP_ROOT/$key"
  content_hash="$(font_set_hash "$fonts")"
  existing="$(find_existing_snapshot "$target_dir" "$content_hash")"
  if [[ -n "$existing" ]]; then
    log "Reusing backup: $existing" >&2
    write_last_snapshot "$target_dir" "$existing"
    printf '%s\n' "$existing"
    return
  fi

  timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
  final="$target_dir/${timestamp}-${content_hash:0:12}"
  mkdir -p "$target_dir"
  temp="$(mktemp -d "$target_dir/.tmp-${timestamp}-$$.XXXXXX")"
  for name in "${FONT_FILES[@]}"; do
    cp -p "$fonts/$name" "$temp/$name"
  done
  font_hash_lines "$temp" > "$temp/SHA256SUMS"
  printf '%s\n' "$content_hash" > "$temp/content-hash.txt"
  {
    printf 'created_utc=%s\n' "$timestamp"
    printf 'target_path=%s\n' "$app"
    printf 'app_version=%s\n' "$(app_version "$app")"
    printf 'variant=%s\n' "$(app_variant "$app")"
  } > "$temp/metadata.txt"
  : > "$temp/.complete"
  mv "$temp" "$final"
  write_last_snapshot "$target_dir" "$final"
  log "Backed up pre-install fonts: $final" >&2
  printf '%s\n' "$final"
}

write_signature_status() {
  local app="$1" snapshot="$2" authority="Unsigned" team="None"
  authority="$(codesign -dv --verbose=2 "$app" 2>&1 | awk -F= '/^Authority=/{print $2; exit}')"
  team="$(codesign -dv --verbose=2 "$app" 2>&1 | awk -F= '/^TeamIdentifier=/{print $2; exit}')"
  [[ -n "$authority" ]] || authority="Ad-hoc or unsigned"
  [[ -n "$team" ]] || team="None"
  {
    printf 'signature_before_install_authority=%s\n' "$authority"
    printf 'signature_before_install_team=%s\n' "$team"
    printf 'signature_restore_note=Restoring fonts does not restore the Ableton Developer ID signature.\n'
  } >> "$snapshot/metadata.txt"
}

latest_snapshot() {
  local app="$1" target_dir pointer dir latest=""
  target_dir="$BACKUP_ROOT/$(target_key "$app")"
  [[ -d "$target_dir" ]] || return 0
  if [[ -f "$target_dir/last-snapshot" && ! -L "$target_dir/last-snapshot" ]]; then
    pointer="$(tr -d '\r\n' < "$target_dir/last-snapshot")"
    if [[ -n "$pointer" && "$pointer" != */* && -d "$target_dir/$pointer" && \
          -f "$target_dir/$pointer/.complete" && -f "$target_dir/$pointer/SHA256SUMS" ]]; then
      printf '%s\n' "$target_dir/$pointer"
      return 0
    fi
  fi
  for dir in "$target_dir"/*; do
    [[ -d "$dir" && -f "$dir/.complete" && -f "$dir/SHA256SUMS" ]] || continue
    [[ -z "$latest" || "$dir" > "$latest" ]] && latest="$dir"
  done
  printf '%s\n' "$latest"
}

verify_snapshot() {
  local dir="$1" name expected actual
  for name in "${FONT_FILES[@]}"; do
    [[ -f "$dir/$name" && ! -L "$dir/$name" ]] || die "Incomplete backup: $dir"
    expected="$(awk -v wanted="$name" '$2 == wanted || $2 == "*" wanted { print tolower($1); exit }' "$dir/SHA256SUMS")"
    actual="$(hash_file "$dir/$name")"
    [[ -n "$expected" && "$actual" == "$expected" ]] || die "Backup checksum failed: $dir/$name"
  done
}

run_privileged() {
  if [[ "$NEED_SUDO" -eq 1 ]]; then
    sudo "$@"
  else
    "$@"
  fi
}

prepare_privileges() {
  local app="$1" fonts
  fonts="$app/Contents/App-Resources/Fonts"
  NEED_SUDO=0
  if [[ ! -w "$fonts" || ! -w "$app/Contents/MacOS/Live" || ! -w "$app/Contents/_CodeSignature" ]]; then
    NEED_SUDO=1
    log "Administrator permission is required to modify this Live app."
    sudo -v
  fi
}

acquire_lock() {
  local app="$1" target_dir pid=""
  target_dir="$BACKUP_ROOT/$(target_key "$app")"
  mkdir -p "$target_dir"
  CURRENT_LOCK_DIR="$target_dir/.installer.lock"
  if ! mkdir "$CURRENT_LOCK_DIR" 2>/dev/null; then
    if [[ -f "$CURRENT_LOCK_DIR/pid" && ! -L "$CURRENT_LOCK_DIR/pid" ]]; then
      pid="$(tr -cd '0-9' < "$CURRENT_LOCK_DIR/pid")"
    fi
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      die "Another installer is already modifying this Live installation."
    fi
    warn "Removing a stale installer lock."
    remove_tree "$CURRENT_LOCK_DIR"
    mkdir "$CURRENT_LOCK_DIR" 2>/dev/null || die "Another installer is already modifying this Live installation."
  fi
  printf '%s\n' "$$" > "$CURRENT_LOCK_DIR/pid"
}

ensure_valid_signature() {
  local app="$1"
  codesign --verify --deep --strict "$app" >/dev/null 2>&1 && return 0
  prepare_privileges "$app"
  warn "The fonts already match, but the App signature is invalid; applying a local ad-hoc signature."
  run_privileged codesign --force --sign - \
    --preserve-metadata=identifier,entitlements,flags,runtime "$app"
  codesign --verify --deep --strict --verbose=2 "$app"
}

copy_font_set() {
  local source="$1" destination="$2" name temp mode uid gid
  for name in "${FONT_FILES[@]}"; do
    temp="$destination/.ableton-pixel-font-${name}-$$.tmp"
    mode="$(stat -f '%Lp' "$destination/$name")"
    uid="$(stat -f '%u' "$destination/$name")"
    gid="$(stat -f '%g' "$destination/$name")"
    run_privileged cp -X "$source/$name" "$temp"
    run_privileged chown "$uid:$gid" "$temp"
    run_privileged chmod "$mode" "$temp"
    run_privileged mv -f "$temp" "$destination/$name"
  done
}

verify_font_set_matches() {
  local expected_dir="$1" actual_dir="$2" name
  for name in "${FONT_FILES[@]}"; do
    [[ "$(hash_file "$expected_dir/$name")" == "$(hash_file "$actual_dir/$name")" ]] || return 1
  done
}

make_signature_rollback() {
  local app="$1" dir
  dir="$(mktemp -d "${TMPDIR:-/tmp}/ableton-pixel-signature.XXXXXX")"
  if ! cp -c -p "$app/Contents/MacOS/Live" "$dir/Live" 2>/dev/null; then
    cp -p "$app/Contents/MacOS/Live" "$dir/Live"
  fi
  cp -p "$app/Contents/_CodeSignature/CodeResources" "$dir/CodeResources"
  printf '%s\n' "$dir"
}

rollback_transaction() {
  local status=$?
  trap - ERR INT TERM
  set +e
  if [[ "$TRANSACTION_ACTIVE" -eq 1 ]]; then
    warn "Installation failed; restoring the state from before this run."
    copy_font_set "$ROLLBACK_FONT_DIR" "$CURRENT_APP/Contents/App-Resources/Fonts"
    if [[ -n "$ROLLBACK_SIGNATURE_DIR" ]]; then
      run_privileged cp -p "$ROLLBACK_SIGNATURE_DIR/Live" "$CURRENT_APP/Contents/MacOS/Live"
      run_privileged cp -p "$ROLLBACK_SIGNATURE_DIR/CodeResources" "$CURRENT_APP/Contents/_CodeSignature/CodeResources"
    fi
    codesign --verify --deep --strict "$CURRENT_APP" >/dev/null 2>&1 || true
  fi
  remove_tree "$ROLLBACK_SIGNATURE_DIR"
  release_lock
  exit "$status"
}

apply_font_set() {
  local app="$1" source="$2" fonts
  fonts="$app/Contents/App-Resources/Fonts"
  local ephemeral_rollback=""

  CURRENT_APP="$app"
  prepare_privileges "$app"
  ephemeral_rollback="$(mktemp -d "${TMPDIR:-/tmp}/ableton-pixel-font-rollback.XXXXXX")"
  local name
  for name in "${FONT_FILES[@]}"; do cp -p "$fonts/$name" "$ephemeral_rollback/$name"; done
  ROLLBACK_FONT_DIR="$ephemeral_rollback"
  ROLLBACK_SIGNATURE_DIR="$(make_signature_rollback "$app")"
  TRANSACTION_ACTIVE=1
  trap rollback_transaction ERR INT TERM

  copy_font_set "$source" "$fonts"
  verify_font_set_matches "$source" "$fonts"

  # Sign only the top-level bundle. --deep signing would rewrite nested code too.
  run_privileged codesign --force --sign - \
    --preserve-metadata=identifier,entitlements,flags,runtime "$app"
  codesign --verify --deep --strict --verbose=2 "$app"

  TRANSACTION_ACTIVE=0
  trap - ERR INT TERM
  remove_tree "$ROLLBACK_SIGNATURE_DIR"
  remove_tree "$ephemeral_rollback"
  ROLLBACK_SIGNATURE_DIR=""
  ROLLBACK_FONT_DIR=""
}

confirm_targets() {
  local app
  log ""
  log "Action: $ACTION"
  log "Target(s):"
  for app in "${TARGETS[@]}"; do
    printf '  - '
    print_candidate "$app"
    printf '    %s\n' "$app"
  done
  if [[ "$DRY_RUN" -eq 1 ]]; then
    return 0
  fi
  [[ "$ASSUME_YES" -eq 1 ]] && return
  warn "macOS requires a local ad-hoc signature after font replacement."
  warn "Restoring fonts later does not restore Ableton's Developer ID signature; an official update/reinstall does."
  printf 'Continue? [y/N]: '
  local answer
  IFS= read -r answer
  [[ "$answer" == "y" || "$answer" == "Y" ]] || die "Cancelled."
}

install_one() {
  local app="$1" fonts matches snapshot
  fonts="$app/Contents/App-Resources/Fonts"
  matches="$(source_match_count "$fonts")"
  if [[ "$matches" -eq "${#FONT_FILES[@]}" ]]; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
      if codesign --verify --deep --strict "$app" >/dev/null 2>&1; then
        log "Already installed: $app"
      else
        log "DRY RUN: fonts already match; would repair the local App signature for $app"
      fi
      return
    fi
    acquire_lock "$app"
    ensure_valid_signature "$app"
    release_lock
    log "Already installed: $app"
    return
  fi
  [[ "$matches" -eq 0 ]] || die "Mixed font state in $app ($matches/4 package fonts). Restore/update Live before installing."
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "DRY RUN: would back up and install into $app"
    return
  fi
  acquire_lock "$app"
  # Another installer may have completed while this process waited for the lock.
  matches="$(source_match_count "$fonts")"
  if [[ "$matches" -eq "${#FONT_FILES[@]}" ]]; then
    ensure_valid_signature "$app"
    release_lock
    log "Already installed: $app"
    return
  fi
  [[ "$matches" -eq 0 ]] || die "Mixed font state in $app ($matches/4 package fonts). Restore/update Live before installing."
  snapshot="$(create_snapshot "$app")"
  verify_snapshot "$snapshot"
  write_signature_status "$app" "$snapshot"
  apply_font_set "$app" "$SOURCE_DIR"
  release_lock
  log "Installed and verified: $app"
}

restore_one() {
  local app="$1" snapshot
  if [[ "$DRY_RUN" -eq 1 ]]; then
    snapshot="$(latest_snapshot "$app")"
    [[ -n "$snapshot" ]] || die "No pre-install font backup found for $app"
    verify_snapshot "$snapshot"
    if verify_font_set_matches "$snapshot" "$app/Contents/App-Resources/Fonts"; then
      if codesign --verify --deep --strict "$app" >/dev/null 2>&1; then
        log "Pre-install fonts are already restored: $app"
      else
        log "DRY RUN: fonts are restored; would repair the local App signature for $app"
      fi
      return
    fi
    log "DRY RUN: would restore $snapshot into $app"
    return
  fi
  acquire_lock "$app"
  snapshot="$(latest_snapshot "$app")"
  [[ -n "$snapshot" ]] || die "No pre-install font backup found for $app"
  verify_snapshot "$snapshot"
  if verify_font_set_matches "$snapshot" "$app/Contents/App-Resources/Fonts"; then
    ensure_valid_signature "$app"
    release_lock
    log "Pre-install fonts are already restored: $app"
    return
  fi
  apply_font_set "$app" "$snapshot"
  release_lock
  log "Restored pre-install fonts: $app"
}

verify_source_fonts
choose_action
discover_apps
choose_targets
confirm_targets
assert_live_closed

for CURRENT_APP in "${TARGETS[@]}"; do
  if [[ "$ACTION" == "restore" ]]; then
    restore_one "$CURRENT_APP"
  else
    install_one "$CURRENT_APP"
  fi
done

log ""
log "Done. Ableton Live was not launched automatically."
