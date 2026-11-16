#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'
REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$REPO_DIR/lib/log.sh"
export DOTFILES_NONINTERACTIVE=1
case "${1:-}" in
  preflight)
    [[ "$(uname -s)" == Linux ]] || { log_err 'Hyprdots installs only on Linux.'; exit 4; }
    [[ "$(id -u)" != 0 ]] || { log_err 'Run as the target desktop user, not root.'; exit 4; }
    [[ -f /usr/share/omarchy/default/hypr/bootstrap.lua ]] || { log_err 'Install Omarchy Quattro first.'; exit 4; }
    for command_name in git sudo python3 jq pacman omarchy hyprctl; do
      command -v "$command_name" >/dev/null || { log_err "Missing prerequisite: $command_name"; exit 4; }
    done
    [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" && -n "${WAYLAND_DISPLAY:-}" ]] || { log_err 'Run from a logged-in Omarchy desktop session.'; exit 4; }
    hyprctl -j monitors >/dev/null || { log_err 'The Hyprland session is unavailable.'; exit 4; }
    [[ "${HYPRDOTS_OFFLINE:-0}" != 1 ]] || { log_err 'Unattended installation requires online theme/plugin acquisition and activation.'; exit 4; }
    bash "$REPO_DIR/packages/linux/install.sh" --check
    # Retirement remains owned by its existing helper. Check authorization in
    # the same detached execution context used by the installer.
    sudo -n -l -- /usr/bin/python3 -B "$REPO_DIR/scripts/retire-stock-themes.py" --non-interactive --user-home "$HOME" >/dev/null || {
      log_err 'Authorize the stock-theme retirement helper before installation.'; exit 4;
    }
    source "$REPO_DIR/lib/plugin-requirements.sh"
    plugin_requirements_validate || { log_err 'Invalid plugin requirements.'; exit 4; }
    requirements="$(plugin_requirements_package_rows)"
    while IFS=$'\t' read -r plugin_id package_source package; do
      [[ -n "$plugin_id" ]] || continue
      if [[ "$package_source" == aur ]]; then
        command -v yay >/dev/null || { log_err 'Install yay before installing enabled AUR plugin dependencies.'; exit 4; }
      else
        sudo -n -l -- "$(command -v pacman)" -S --needed --noconfirm -- "$package" >/dev/null || { log_err "Authorize installation of plugin dependency: $package"; exit 4; }
      fi
    done <<< "$requirements"
    PLUGINS_LOCK="$REPO_DIR/config/plugins.lock.tsv"
    THEMES_LOCK="$REPO_DIR/config/themes.lock.tsv"
    source "$REPO_DIR/lib/plugins.sh"
    source "$REPO_DIR/lib/themes.sh"
    declare -A checked_sources=()
    check_source() {
      local url="$1"
      [[ -z "${checked_sources[$url]:-}" ]] || return 0
      git ls-remote -- "$url" HEAD >/dev/null || { log_err 'A pinned source is inaccessible; prepare Git authentication and SSH host keys first.'; return 4; }
      checked_sources[$url]=1
    }
    check_plugin() { validate_locked_plugin_url "$2" && check_source "$2"; }
    check_theme() { check_source "$3"; }
    locked_plugins_each check_plugin
    locked_themes_each check_theme
    log_ok 'Unattended installation prerequisites are ready.'
    ;;
  install) exec "$REPO_DIR/bootstrap.sh" ;;
  verify) exec "$REPO_DIR/doctor.sh" ;;
  *) log_err 'Expected preflight, install, or verify.'; exit 2 ;;
esac
