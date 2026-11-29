#!/usr/bin/env bash
# hyprdots/lib/selection.sh
# Profiles and this machine's applied selection. Source this; do not execute.
# The desktop layer always installs; "apps" (packages/linux/pacman.txt and
# aur.txt) is the one optional group. packages/profiles.txt is parsed, never
# sourced. The record lives outside Git:
#   $XDG_STATE_HOME/hyprdots/selection   profile=NAME / with=... / without=...
# No record means the full profile.

_hypr_selection_repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
HYPRDOTS_GROUPS=(apps)

hypr_selection_file() {
  printf '%s\n' "${HYPRDOTS_SELECTION_FILE:-${XDG_STATE_HOME:-$HOME/.local/state}/hyprdots/selection}"
}

_hypr_profiles_file() { printf '%s\n' "${HYPRDOTS_PROFILES_FILE:-$_hypr_selection_repo/packages/profiles.txt}"; }

hypr_profiles_list() {
  awk -F= '{ sub(/#.*/, "") } NF >= 2 { gsub(/[ \t]/, "", $1); if (length($1)) print $1 }' "$(_hypr_profiles_file)"
}

# hypr_profile_groups NAME: groups of one profile; status 1 if unknown.
hypr_profile_groups() {
  awk -F= -v want="$1" '{ sub(/#.*/, "") }
    NF >= 2 { name = $1; gsub(/[ \t]/, "", name)
              if (name == want) { found = 1; n = split($2, parts, /[ \t]+/)
                for (i = 1; i <= n; i++) if (length(parts[i])) print parts[i] } }
    END { exit found ? 0 : 1 }' "$(_hypr_profiles_file)"
}

# hypr_selection_read: sets HYPR_SEL_PROFILE, HYPR_SEL_WITH, HYPR_SEL_WITHOUT.
hypr_selection_read() {
  local file key value
  file="$(hypr_selection_file)"
  HYPR_SEL_PROFILE=full HYPR_SEL_WITH='' HYPR_SEL_WITHOUT=''
  # Preflight hands an unrecorded request to child scripts through the environment.
  if [[ "${HYPRDOTS_SELECTION_PENDING:-0}" == 1 ]]; then
    HYPR_SEL_PROFILE="${HYPRDOTS_PENDING_PROFILE:-full}"
    HYPR_SEL_WITH="${HYPRDOTS_PENDING_WITH:-}" HYPR_SEL_WITHOUT="${HYPRDOTS_PENDING_WITHOUT:-}"
    return 0
  fi
  [[ -r "$file" ]] || return 0
  while IFS='=' read -r key value || [[ -n "$key" ]]; do
    value="${value%$'\r'}"
    case "$key" in
      profile) HYPR_SEL_PROFILE="$value" ;;
      with) HYPR_SEL_WITH="$value" ;;
      without) HYPR_SEL_WITHOUT="$value" ;;
    esac
  done < "$file"
}

_hypr_words() { # unique words of "$1" that are not in "$2"
  local word out='' old_ifs="$IFS"
  IFS=' '
  for word in $1; do
    [[ " $2 " != *" $word "* && " $out " != *" $word "* ]] || continue
    out="${out:+$out }$word"
  done
  IFS="$old_ifs"
  printf '%s\n' "$out"
}

# hypr_selection_merge NEW_PROFILE "ADD ..." "REMOVE ...": an explicit profile
# starts a fresh selection; otherwise add-ons accumulate on the recorded one.
hypr_selection_merge() {
  local new_profile="$1" add="${2//,/ }" remove="${3//,/ }"
  hypr_selection_read
  if [[ -n "$new_profile" ]]; then
    HYPR_SEL_PROFILE="$new_profile" HYPR_SEL_WITH='' HYPR_SEL_WITHOUT=''
  fi
  HYPR_SEL_WITH="$(_hypr_words "$HYPR_SEL_WITH $add" "$remove")"
  HYPR_SEL_WITHOUT="$(_hypr_words "$HYPR_SEL_WITHOUT $remove" "$add")"
}

# hypr_selection_validate: status 2 names the first unknown profile or group.
hypr_selection_validate() {
  local name old_ifs="$IFS"
  hypr_profiles_list | grep -Fxq -- "$HYPR_SEL_PROFILE" || { printf 'Unknown profile: %s\n' "$HYPR_SEL_PROFILE" >&2; return 2; }
  IFS=' '
  for name in $HYPR_SEL_WITH $HYPR_SEL_WITHOUT $(hypr_profile_groups "$HYPR_SEL_PROFILE" | tr '\n' ' '); do
    [[ " ${HYPRDOTS_GROUPS[*]} " == *" $name "* ]] || { IFS="$old_ifs"; printf 'Unknown group: %s\n' "$name" >&2; return 2; }
  done
  IFS="$old_ifs"
}

hypr_selection_write() {
  local file temporary
  file="$(hypr_selection_file)"
  mkdir -p -- "$(dirname -- "$file")" || return 1
  temporary="$(mktemp "${file}.XXXXXX")" || return 1
  printf 'profile=%s\nwith=%s\nwithout=%s\n' "$HYPR_SEL_PROFILE" "$HYPR_SEL_WITH" "$HYPR_SEL_WITHOUT" > "$temporary" || { rm -f -- "$temporary"; return 1; }
  mv -- "$temporary" "$file"
}

# hypr_selection_has_group GROUP: 0 selected, 1 not selected, 2 when the
# selection names an unknown profile or group. Uses HYPR_SEL_* when resolved.
hypr_selection_has_group() {
  local groups
  [[ -n "${HYPR_SEL_PROFILE:-}" ]] || hypr_selection_read
  if ! hypr_selection_validate; then
    printf 'Invalid Hyprdots selection (profile=%s with=%s without=%s), recorded in %s\n' \
      "$HYPR_SEL_PROFILE" "$HYPR_SEL_WITH" "$HYPR_SEL_WITHOUT" "$(hypr_selection_file)" >&2
    printf '%s\n' 'Fix: ./install.sh --non-interactive --profile full   (or another profile from ./install.sh --list)' >&2
    return 2
  fi
  [[ " $HYPR_SEL_WITHOUT " != *" $1 "* ]] || return 1
  [[ " $HYPR_SEL_WITH " != *" $1 "* ]] || return 0
  groups="$(hypr_profile_groups "$HYPR_SEL_PROFILE")"
  [[ $'\n'"$groups"$'\n' == *$'\n'"$1"$'\n'* ]]
}

# hypr_selection_list: the menu in the form Setupdots reads.
hypr_selection_list() {
  local name manifest_dir="$_hypr_selection_repo/packages/linux"
  printf 'default\tfull\n'
  for name in $(hypr_profiles_list); do
    printf 'profile\t%s\t%s\n' "$name" "$(hypr_profile_groups "$name" | tr '\n' ' ' | sed 's/ $//')"
  done
  printf 'group\tapps\t%s\n' "$(cat "$manifest_dir/pacman.txt" "$manifest_dir/aur.txt" | awk '{ sub(/#.*/, ""); gsub(/^[ \t]+|[ \t]+$/, ""); if (length) print }' | tr '\n' ' ' | sed 's/ $//')"
}
