#!/usr/bin/env bash
# hyprdots/scripts/install-steps.sh
# The install steps behind ./install.sh; not meant to be run directly.
set -euo pipefail
IFS=$'\n\t'

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-${(%):-%N}}")/.." &>/dev/null && pwd)"
source "$REPO_DIR/lib/log.sh"
source "$REPO_DIR/lib/detect.sh"
source "$REPO_DIR/lib/env.sh"

assert_linux
ensure_hyprdots_env "$REPO_DIR"
log_info "HYPR_DOTS_DIR: $HYPR_DOTS_DIR"

if [[ ! -d /usr/share/omarchy || ! -f /usr/share/omarchy/default/hypr/bootstrap.lua ]]; then
  log_err "Install Omarchy Quattro before installing hyprdots"
  exit 1
fi

log_step "1/5 Backing up conflicting owned paths"
"$REPO_DIR/scripts/backup.sh"

log_step "2/5 Installing declared personal packages"
"$REPO_DIR/packages/linux/install.sh"

log_step "3/5 Installing device rules and sleep hooks"
"$REPO_DIR/scripts/install-udev-rules.sh"
"$REPO_DIR/scripts/install-sleep-hooks.sh"

log_step "4/5 Installing configuration"
# The install step below can repair absent models. Routine sync cannot.
HYPRDOTS_INSTALLING=1 "$REPO_DIR/sync.sh"
bash "$REPO_DIR/scripts/voxtype.sh" install
"$REPO_DIR/themes.sh" retire-stock
"$REPO_DIR/themes.sh" sync

log_step "5/5 Preparing enabled plugin dependencies"
plugin_setup_status=0
if [[ "${DOTFILES_NONINTERACTIVE:-0}" == 1 ]]; then
  "$REPO_DIR/scripts/setup-plugins.sh" --yes || plugin_setup_status=$?
else
  "$REPO_DIR/scripts/setup-plugins.sh" || plugin_setup_status=$?
fi

# ./install.sh runs doctor.sh after these steps.
if (( plugin_setup_status != 0 )); then
  log_err "The safe changes were made, but plugin dependencies are incomplete"
  exit 1
fi

log_ok "Hyprdots install steps complete"
