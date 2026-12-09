#!/usr/bin/env bash
# hyprdots/lib/shell-settings.sh
# Omarchy shell settings (ADR-0003). Source this; do not execute.
# Needs REPO_DIR and lib/log.sh. Linux only.
#
# Omarchy owns ~/.config/omarchy/shell.json and rewrites it whenever a setting
# changes from the menu or the omarchy CLI. Hyprdots keeps only the intended
# settings in its own copy and merges them into the live file. A setting is
# every path in the hyprdots copy that leads to a non-object value; arrays,
# such as a bar section's widget list, are single values and replaced whole.
# Live keys that hyprdots does not declare are left alone.

SHELL_SETTINGS_FILE="${SHELL_SETTINGS_FILE:-$REPO_DIR/active/omarchy/.config/omarchy/shell.json}"
SHELL_LIVE_FILE="${SHELL_LIVE_FILE:-$HOME/.config/omarchy/shell.json}"

# Shared jq definitions: settings paths and a getpath that tolerates live
# values whose shape differs from the hyprdots copy.
_SHELL_SETTINGS_JQ='
def settings: if type == "object" then to_entries[] as $e | ($e.value | settings | [$e.key] + .) else [] end;
def at($p): try getpath($p) catch null;
def name($p): $p | map(tostring) | join(".");
'

shell_settings_valid() {
  jq -e 'type == "object"' "$1" >/dev/null 2>&1
}

# shell_settings_drift: print "SETTING<TAB>LIVE<TAB>HYPRDOTS" (values as JSON)
# for each declared setting whose live value differs. A missing live file
# counts as empty.
shell_settings_drift() {
  local live="$SHELL_LIVE_FILE"
  shell_settings_valid "$SHELL_SETTINGS_FILE" || { log_err "Invalid JSON object: $SHELL_SETTINGS_FILE"; return 1; }
  if [[ -e "$live" ]]; then
    shell_settings_valid "$live" || { log_err "Invalid JSON object: $live"; return 1; }
  else
    live=/dev/null
  fi
  jq -rn --slurpfile want "$SHELL_SETTINGS_FILE" --rawfile live "$live" "$_SHELL_SETTINGS_JQ"'
    $want[0] as $w | ($live | if . == "" then {} else fromjson end) as $l
    | $w | settings as $p
    | select(($l | at($p)) != ($w | getpath($p)))
    | [name($p), ($l | at($p) | tojson), ($w | getpath($p) | tojson)] | @tsv'
}

# Write STDIN to FILE atomically, keeping FILE's mode (MODE when it is new).
shell_settings_write() {
  local file="$1" mode="$2" tmp
  [[ ! -e "$file" ]] || mode="$(stat -c '%a' -- "$file")"
  tmp="$(mktemp "$file.XXXXXX")" || return 1
  if ! cat > "$tmp" || ! chmod "$mode" "$tmp" || ! mv -- "$tmp" "$file"; then
    rm -f -- "$tmp"
    return 1
  fi
}

# sync_shell_settings: merge the declared settings into Omarchy's live file.
sync_shell_settings() {
  local live="$SHELL_LIVE_FILE" drift merged

  shell_settings_valid "$SHELL_SETTINGS_FILE" || { log_err "Invalid JSON object: $SHELL_SETTINGS_FILE"; return 1; }
  if [[ -L "$live" ]]; then
    # Hyprdots used to link this file; turn that link into Omarchy's own copy.
    if [[ "$(realpath -- "$live" 2>/dev/null)" != "$(realpath -- "$SHELL_SETTINGS_FILE")" ]]; then
      log_err "Foreign link at $live; move it aside, then run ./sync.sh"
      return 1
    fi
    cp --remove-destination -- "$SHELL_SETTINGS_FILE" "$live" || return 1
    chmod 600 -- "$live" || return 1
    log_replace "Replaced the $live link with Omarchy's own copy"
  fi

  drift="$(shell_settings_drift)" || return 1
  if [[ -z "$drift" ]]; then
    log_ok "Omarchy shell settings match hyprdots"
    return 0
  fi

  mkdir -p -- "$(dirname -- "$live")" || return 1
  merged="$(jq -n --slurpfile want "$SHELL_SETTINGS_FILE" \
      --rawfile live "$([[ -e "$live" ]] && printf '%s' "$live" || printf /dev/null)" \
      "$_SHELL_SETTINGS_JQ"'
    $want[0] as $w | ($live | if . == "" then {} else fromjson end) as $l
    | reduce ($w | settings) as $p ($l; setpath($p; $w | getpath($p)))')" || {
    log_err "Could not merge hyprdots settings into $live"
    return 1
  }
  printf '%s\n' "$merged" | shell_settings_write "$live" 600 || {
    log_err "Could not write $live"
    return 1
  }
  while IFS=$'\t' read -r setting _ _; do
    log_config "Applied shell setting: $setting"
  done <<< "$drift"
}

# keep_shell_settings: copy the live value of every declared setting back into
# the hyprdots copy. Settings missing from the live file keep their hyprdots
# value; live-only keys are not added.
keep_shell_settings() {
  local live="$SHELL_LIVE_FILE" drift kept

  [[ -f "$live" && ! -L "$live" ]] || { log_err "No Omarchy shell settings file at $live; run ./sync.sh"; return 1; }
  drift="$(shell_settings_drift)" || return 1
  if [[ -z "$drift" ]]; then
    log_ok "Omarchy shell settings already match hyprdots; nothing to keep"
    return 0
  fi

  kept="$(jq -n --slurpfile want "$SHELL_SETTINGS_FILE" --slurpfile live "$live" "$_SHELL_SETTINGS_JQ"'
    $want[0] as $w | $live[0] as $l
    | reduce ($w | settings) as $p ($w;
        ($l | at($p)) as $v | if $v == null then . else setpath($p; $v) end)')" || {
    log_err "Could not read settings from $live"
    return 1
  }
  printf '%s\n' "$kept" | shell_settings_write "$SHELL_SETTINGS_FILE" 644 || {
    log_err "Could not write $SHELL_SETTINGS_FILE"
    return 1
  }
  while IFS=$'\t' read -r setting live_value _; do
    if [[ "$live_value" == null ]]; then
      log_warn "Not on screen, kept the hyprdots value: $setting"
    else
      log_config "Kept shell setting: $setting = $live_value"
    fi
  done <<< "$drift"
  log_info "Review and commit: git -C $REPO_DIR diff -- ${SHELL_SETTINGS_FILE#"$REPO_DIR"/}"
}
