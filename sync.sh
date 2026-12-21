#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-${(%):-%N}}")" &>/dev/null && pwd)"
LINKS_MANIFEST="${LINKS_MANIFEST:-$REPO_DIR/config/links.tsv}"
RETIRED_LINKS="${RETIRED_LINKS:-$REPO_DIR/config/retired-links.txt}"
PLUGINS_LOCK="${PLUGINS_LOCK:-$REPO_DIR/config/plugins.lock.tsv}"
THEMES_LOCK="${THEMES_LOCK:-$REPO_DIR/config/themes.lock.tsv}"

source "$REPO_DIR/lib/log.sh"
source "$REPO_DIR/lib/detect.sh"
source "$REPO_DIR/lib/env.sh"
source "$REPO_DIR/lib/manifest.sh"
source "$REPO_DIR/lib/link.sh"
source "$REPO_DIR/lib/plugins.sh"
source "$REPO_DIR/lib/themes.sh"
source "$REPO_DIR/lib/font.sh"
source "$REPO_DIR/lib/shell-settings.sh"

case "${1:-}" in
  "") ;;
  --keep-shell)
    # Copy Omarchy shell settings changed from the menu back into hyprdots.
    [[ $# -eq 1 ]] || { log_err "Usage: ./sync.sh [--keep-shell]"; exit 64; }
    keep_shell_settings
    exit
    ;;
  *) log_err "Usage: ./sync.sh [--keep-shell]"; exit 64 ;;
esac

assert_linux
ensure_hyprdots_env "$REPO_DIR"
log_info "HYPR_DOTS_DIR: $HYPR_DOTS_DIR"

if [[ ! -d /usr/share/omarchy || ! -f /usr/share/omarchy/default/hypr/bootstrap.lua ]]; then
  log_err "Omarchy Quattro with Lua Hyprland configuration is required"
  exit 1
fi

# Links, themes, plugins, and the font converge independently: one refused path or
# unreachable pin is reported at the end instead of hiding the other steps.
failed_steps=()

log_step "Installing explicitly owned configuration"
manifest_status=0
install_manifest || manifest_status=$?
if (( manifest_status == 2 )); then
  log_err "Managed configuration roots are unsafe; nothing else was changed"
  exit 1
fi
(( manifest_status == 0 )) || failed_steps+=("owned configuration")

if [[ "${HYPRDOTS_INSTALLING:-0}" != 1 ]]; then
  bash "$REPO_DIR/scripts/voxtype.sh" sync || failed_steps+=("Voxtype")
fi

log_step "Applying Omarchy shell settings"
sync_shell_settings || failed_steps+=("shell settings")

log_step "Reconciling pinned Omarchy themes"
sync_locked_themes || failed_steps+=("themes")

log_step "Reconciling pinned community plugins"
reconcile_locked_plugins || failed_steps+=("plugins")

log_step "Converging monospace font"
sync_font || failed_steps+=("font")

if [[ "${HYPRDOTS_OFFLINE:-0}" == "1" ]]; then
  log_info "Offline mode: service reloads skipped"
elif omarchy-shell shell ping >/dev/null 2>&1; then
  omarchy-shell shell rescanPlugins >/dev/null
  omarchy-shell shell reloadConfig >/dev/null
  log_ok "Reloaded Omarchy shell configuration"
else
  log_info "Omarchy shell is not running; plugins will load at next login"
fi

if [[ "${HYPRDOTS_OFFLINE:-0}" == "1" ]]; then
  :
elif hyprctl instances >/dev/null 2>&1; then
  hyprctl reload >/dev/null
  log_ok "Reloaded Hyprland"
else
  log_info "Hyprland is not running; configuration will load at next login"
fi

if (( ${#failed_steps[@]} )); then
  log_err "Hyprdots sync incomplete: ${failed_steps[*]} (see errors above; ./doctor.sh names the fix)"
  exit 1
fi
log_ok "Hyprdots sync complete"
