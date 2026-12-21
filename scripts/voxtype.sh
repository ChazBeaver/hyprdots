#!/usr/bin/env bash
# Install is the only path allowed to download models or select a backend.
set -euo pipefail
IFS=$'\n\t'
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$repo/lib/log.sh"
source "$repo/lib/selection.sh"
mode="${1:-}"
case "$mode" in install|sync|check) ;; *) exit 64 ;; esac
hypr_selection_has_group apps || { [[ $? == 1 ]] && exit 0; exit 1; }
config="$HOME/.config/voxtype/config.toml"
models="${XDG_DATA_HOME:-$HOME/.local/share}/voxtype/models"
unit=voxtype.service
dropin="$HOME/.config/systemd/user/$unit.d/90-hyprdots-local.conf"
media="$HOME/.local/bin/hyprdots-voxtype-media"
shortcuts="$HOME/.config/voxtype/shortcuts.lua"

fail() { log_err "$*"; exit 1; }
if [[ "$mode" == sync ]]; then
  [[ "${HYPRDOTS_OFFLINE:-0}" != 1 ]] || exit 0
  if [[ ! -f "$config" ]] || ! command -v voxtype >/dev/null ||
     [[ "$(omarchy default dictation 2>/dev/null || true)" != voxtype ]]; then
    log_info "Voxtype is not set up yet. Run ./install.sh reinstall to select it."
    exit 0
  fi
fi
[[ "${XDG_CONFIG_HOME:-$HOME/.config}" == "$HOME/.config" ]] ||
  fail "Voxtype needs the same ~/.config root as the hyprdots links."
[[ "$media" -ef "$repo/bin/linux/hyprdots-voxtype-media.py" && -x "$media" &&
   "$shortcuts" -ef "$repo/config/voxtype/shortcuts.lua" &&
   "$dropin" -ef "$repo/config/voxtype/90-hyprdots-local.conf" ]] ||
  fail "Missing Voxtype links. Resolve link conflicts and run ./sync.sh."
for tool in voxtype pactl wtype; do
  command -v "$tool" >/dev/null || fail "Missing $tool. Run ./install.sh reinstall."
done
python3 -I -c 'import tomlkit; from gi.repository import Gio' ||
  fail "Missing Voxtype integration dependencies. Run ./install.sh reinstall."

if [[ "$mode" != install ]]; then
  [[ -s "$models/ggml-medium.en.bin" && -s "$models/ggml-silero-vad.bin" ]] ||
    fail "Missing local Whisper or Silero model. Run ./install.sh reinstall."
fi
if [[ "$mode" == check ]]; then
  python3 -IB "$repo/scripts/voxtype-settings.py" check "$config" >/dev/null ||
    fail "Check Voxtype settings and run ./sync.sh."
  [[ "$(omarchy default dictation)" == voxtype ]] &&
    systemctl --user is-enabled --quiet "$unit" && systemctl --user is-active --quiet "$unit" ||
    fail "Voxtype must be selected, enabled and running. Run ./install.sh reinstall."
  properties="$(systemctl --user show "$unit" -p PrivateNetwork -p RestrictAddressFamilies \
    -p NoNewPrivileges -p LimitCORE -p UMask -p NeedDaemonReload)"
  for required in PrivateNetwork=yes RestrictAddressFamilies=AF_UNIX NoNewPrivileges=yes \
      LimitCORE=0 UMask=0077 NeedDaemonReload=no; do
    grep -Fxq "$required" <<< "$properties" || fail "Voxtype needs $required. Run ./sync.sh."
  done
  voxtype config validate-selection >/dev/null || fail "Run ./install.sh reinstall to repair Voxtype."
  log_ok "Local Voxtype settings, models and user service are ready"
  exit 0
fi

active=false
if systemctl --user is-active --quiet "$unit"; then
  active=true
  [[ "$(voxtype status)" == idle ]] || fail "Voxtype is busy. Retry when idle."
fi
if [[ "$mode" == install && ! -s "$models/ggml-silero-vad.bin" ]]; then
  voxtype setup vad
fi
result="$(python3 -IB "$repo/scripts/voxtype-settings.py" "$mode" "$config")"
reload="$(systemctl --user show "$unit" -p NeedDaemonReload --value 2>/dev/null || true)"
if [[ "$mode" == install || "$reload" == yes ]]; then
  systemctl --user daemon-reload
fi
if [[ "$mode" == install ]]; then
  # Omarchy reuses our config, downloads its missing Whisper model, sets up
  # the user unit and switches dictation through its own backend selector.
  omarchy install dictation voxtype
fi
if [[ "$active" == true && ( "$result" == changed || "$reload" == yes ) ]]; then
  voxtype config validate-selection --require-idle
  systemctl --user restart "$unit"
fi
log_ok "Applied local Voxtype policy"
