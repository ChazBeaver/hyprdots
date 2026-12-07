#!/usr/bin/env bash
# hyprdots/lib/font.sh
# The monospace font preference (ADR-0002). Source this; do not execute.
# Needs REPO_DIR and lib/log.sh. Linux only.

FONT_FILE="${FONT_FILE:-$REPO_DIR/config/font.txt}"

# font_desired: print the one family declared in config/font.txt.
font_desired() {
  local line family='' count=0
  [[ -r "$FONT_FILE" ]] || { log_err "Missing font declaration: $FONT_FILE"; return 1; }
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    family="$line"
    count=$((count + 1))
  done < "$FONT_FILE"
  if (( count != 1 )); then
    log_err "$FONT_FILE must name exactly one font family (found $count)"
    return 1
  fi
  if [[ "$family" == *[[:cntrl:]]* ]]; then
    log_err "$FONT_FILE contains control characters"
    return 1
  fi
  printf '%s\n' "$family"
}

# font_installed FAMILY: true when fontconfig knows the family by that exact name.
font_installed() {
  local families
  families="$(fc-list : family 2>/dev/null | tr ',' '\n')" || return 1
  grep -Fxq -- "$1" <<< "$families"
}

# font_current: the family Omarchy reports for "monospace".
font_current() {
  local current
  current="$(omarchy font current 2>/dev/null)" || return 0
  printf '%s\n' "${current%%$'\n'*}"
}

# font_ghostty_tracked: print "CHECKOUT<TAB>FILE" when the Ghostty config
# resolves into a Git checkout (appdots links the directory). Status 1 otherwise.
font_ghostty_tracked() {
  local config="$HOME/.config/ghostty/config" real top
  [[ -f "$config" ]] || return 1
  real="$(realpath -- "$config")" || return 1
  top="$(git -C "$(dirname -- "$real")" rev-parse --show-toplevel 2>/dev/null)" || return 1
  printf '%s\t%s\n' "$top" "$real"
}

font_file_dirty() {
  [[ -n "$(git -C "$1" status --porcelain -- "$2" 2>/dev/null)" ]]
}

# sync_font: apply the declared family through Omarchy when it has drifted.
sync_font() {
  local desired current tracked='' top='' real='' dirty_before=false
  desired="$(font_desired)" || return 1
  if ! font_installed "$desired"; then
    log_err "Font is not installed: $desired. Run ./install.sh to install packages/linux/required.txt."
    return 1
  fi
  current="$(font_current)"
  if [[ "$current" == "$desired" ]]; then
    log_ok "Monospace font is $desired"
    return 0
  fi

  if tracked="$(font_ghostty_tracked)"; then
    IFS=$'\t' read -r top real <<< "$tracked"
    ! font_file_dirty "$top" "$real" || dirty_before=true
  fi

  log_config "Monospace font is ${current:-unset}; applying $desired"
  local headless=0
  if [[ "${HYPRDOTS_OFFLINE:-0}" == 1 ]] || ! hyprctl instances >/dev/null 2>&1; then
    headless=1
  fi
  if ! OMARCHY_FONT_HEADLESS="$headless" omarchy font set "$desired"; then
    log_err "omarchy font set failed for $desired"
    return 1
  fi

  current="$(font_current)"
  if [[ "$current" != "$desired" ]]; then
    log_err "Monospace font is still ${current:-unset} after applying $desired"
    return 1
  fi
  if [[ -n "$top" ]] && font_file_dirty "$top" "$real"; then
    if [[ "$dirty_before" == true ]]; then
      log_err "Ghostty config already had uncommitted changes and still does: $real (git -C $top diff)"
    else
      log_err "Applying the font changed a tracked Ghostty config: $real (git -C $top diff)"
    fi
    return 1
  fi
  log_ok "Monospace font set to $desired"
}
