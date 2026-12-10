#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'
REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$REPO_DIR/lib/log.sh"
source "$REPO_DIR/lib/selection.sh"
# A manual ./install.sh run records its selection here and then runs
# the install steps itself, so only the unattended stages force non-interactive mode.
[[ "${1:-}" == record ]] || export DOTFILES_NONINTERACTIVE=1

# Combine the caller's request with this machine's recorded selection. Unknown
# names stop here with status 2, before anything is changed.
resolve_request() {
  hypr_selection_merge "${DOTFILES_INSTALL_PROFILE:-}" "${DOTFILES_INSTALL_WITH:-}" "${DOTFILES_INSTALL_WITHOUT:-}"
  hypr_selection_validate || exit 2
  case "${DOTFILES_INSTALL_PACKAGES:-}" in
    ''|install) ;;
    *) log_err 'Hyprdots always installs its packages; --packages check is not supported.'; exit 2 ;;
  esac
}

case "${1:-}" in
  list) hypr_selection_list ;;
  preflight)
    resolve_request
    [[ "$(uname -s)" == Linux ]] || { log_err 'Hyprdots installs only on Linux.'; exit 4; }
    [[ "$(id -u)" != 0 ]] || { log_err 'Run as the target desktop user, not root.'; exit 4; }
    [[ -f /usr/share/omarchy/default/hypr/bootstrap.lua ]] || { log_err 'Install Omarchy Quattro first.'; exit 4; }
    for command_name in git sudo python3 jq pacman omarchy hyprctl; do
      command -v "$command_name" >/dev/null || { log_err "Missing prerequisite: $command_name"; exit 4; }
    done
    [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" && -n "${WAYLAND_DISPLAY:-}" ]] || { log_err 'Run from a logged-in Omarchy desktop session.'; exit 4; }
    hyprctl -j monitors >/dev/null || { log_err 'The Hyprland session is unavailable.'; exit 4; }
    [[ "${HYPRDOTS_OFFLINE:-0}" != 1 ]] || { log_err 'Unattended installation requires online theme/plugin acquisition and activation.'; exit 4; }
    # The package check must see the requested selection, which is not recorded yet.
    HYPRDOTS_SELECTION_PENDING=1 HYPRDOTS_PENDING_PROFILE="$HYPR_SEL_PROFILE" \
      HYPRDOTS_PENDING_WITH="$HYPR_SEL_WITH" HYPRDOTS_PENDING_WITHOUT="$HYPR_SEL_WITHOUT" \
      bash "$REPO_DIR/packages/linux/install.sh" --check
    # Retirement remains owned by its existing helper. Check authorization in
    # the same detached execution context used by the installer.
    sudo -n -l -- /usr/bin/python3 -B "$REPO_DIR/scripts/retire-stock-themes.py" --non-interactive --user-home "$HOME" >/dev/null || {
      log_err 'Authorize the stock-theme retirement helper before installation.'; exit 4;
    }
    bash "$REPO_DIR/scripts/install-udev-rules.sh" --check
    bash "$REPO_DIR/scripts/install-sleep-hooks.sh" --check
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
  record)
    # Used by a manual ./install.sh run, which then runs the install steps in the terminal.
    resolve_request
    hypr_selection_write
    log_info "Installing profile $HYPR_SEL_PROFILE" ;;
  install)
    resolve_request
    hypr_selection_write
    exec "$REPO_DIR/scripts/install-steps.sh" ;;
  verify) exec "$REPO_DIR/doctor.sh" ;;
  *) log_err 'Expected list, preflight, record, install, or verify.'; exit 2 ;;
esac
