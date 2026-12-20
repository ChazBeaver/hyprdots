#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT

# Exercise the installed coffee cup against our idle service in a separate
# home with no compositor, desktop bus, or live idle timers.
export OMARCHY_PATH=/usr/share/omarchy HOME="$fixture"
export XDG_RUNTIME_DIR="$fixture/run" XDG_CONFIG_HOME="$fixture/config"
export XDG_CACHE_HOME="$fixture/cache" XDG_STATE_HOME="$fixture/state"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$fixture/no-bus"
export QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME= QT_QUICK_BACKEND=software
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE OMARCHY_LANGUAGE_FILE
mkdir -pm 700 "$fixture"/{run,config,cache,state,app,.local/state/omarchy/indicators}
ln -s "$OMARCHY_PATH"/shell/{Commons,Ui} "$fixture/app/"
ln -s "$OMARCHY_PATH/shell/plugins/bar/indicators" "$fixture/app/indicators"
ln -s "$repo/active/omarchy/.config/omarchy/plugins/chaz.idle" "$fixture/app/idle"
cp "$repo/tests/idle/StayAwake.qml" "$fixture/app/shell.qml"
if ! timeout 10 quickshell --path "$fixture/app" --no-color >"$fixture/log" 2>&1 ||
    ! grep -q IDLE_PASS "$fixture/log" || grep -Eq 'TypeError:|ReferenceError:|Error:' "$fixture/log"; then
  cat "$fixture/log" >&2
  exit 1
fi
[[ ! -e "$fixture/.local/state/omarchy/indicators/stay-awake" ]]
printf 'PASS: Stay Awake indicator and keyboard shortcut share the idle state\n'
