#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'
# hyprdots/doctor/shell-settings.sh
# Read-only: Omarchy's shell.json holds every setting hyprdots declares (ADR-0003).

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-${(%):-%N}}")/.." &>/dev/null && pwd)"
source "$REPO_DIR/lib/log.sh"
source "$REPO_DIR/lib/shell-settings.sh"

if [[ -L "$SHELL_LIVE_FILE" ]]; then
  log_err "$SHELL_LIVE_FILE is a link; Omarchy must own a real file (run ./sync.sh)"
  exit 1
fi
if [[ ! -e "$SHELL_LIVE_FILE" ]]; then
  log_err "Missing Omarchy shell settings: $SHELL_LIVE_FILE (run ./sync.sh)"
  exit 1
fi

drift="$(shell_settings_drift)" || exit 1
if [[ -z "$drift" ]]; then
  log_ok "Omarchy shell settings match hyprdots"
  exit 0
fi

while IFS=$'\t' read -r setting live_value wanted; do
  log_err "Shell setting $setting is $live_value on screen, $wanted in hyprdots"
done <<< "$drift"
log_info "Keep what is on screen: ./sync.sh --keep-shell, then commit"
log_info "Restore the hyprdots values: ./sync.sh"
exit 1
