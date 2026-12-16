#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
config="$REPO_DIR/active/omarchy/.config/omarchy"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT

# Exercise the actual inherited button in a private, offscreen Quickshell.
export OMARCHY_PATH=/usr/share/omarchy HOME="$fixture"
export XDG_RUNTIME_DIR="$fixture/run" XDG_CONFIG_HOME="$fixture/config"
export XDG_CACHE_HOME="$fixture/cache" XDG_STATE_HOME="$fixture/state"
export QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME= QT_QUICK_BACKEND=software
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE OMARCHY_LANGUAGE_FILE
mkdir -m 700 "$fixture"/{run,config,cache,state,app}
ln -s "$OMARCHY_PATH"/shell/{Commons,Ui} "$fixture/app/"
ln -s "$config/plugins/chaz.clock" "$fixture/app/clock"
cp "$REPO_DIR/tests/clock/Clock.qml" "$fixture/app/shell.qml"
clock_entry="$(jq -ce '.bar.layout.center[] | select(.id == "chaz.clock")' "$config/shell.json")"
menu="$(sed '/^[[:space:]]*\/\//d' "$config/extensions/omarchy-menu.jsonc" |
  jq -ce '[to_entries[] | select(.key | startswith("appearance.top-bar.indicators.clock.")) | .value]')"
export CLOCK_ENTRY="$clock_entry" CLOCK_MENU="$menu"
if ! timeout 10 quickshell --path "$fixture/app" --no-color >"$fixture/log" 2>&1 ||
    ! grep -q CLOCK_PASS "$fixture/log" || grep -Eq 'TypeError:|ReferenceError:' "$fixture/log"; then
  cat "$fixture/log" >&2
  exit 1
fi
printf 'PASS: clock date order, right-click cycles, saved settings and menu actions\n'
