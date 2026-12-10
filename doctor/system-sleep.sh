#!/usr/bin/env bash
# hyprdots/doctor/system-sleep.sh
# Read-only: every hook in config/system-sleep/ is installed in
# /usr/lib/systemd/system-sleep/ exactly as shipped and executable.
set -euo pipefail
IFS=$'\n\t'

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." &>/dev/null && pwd)"
source "$REPO_DIR/lib/log.sh"
source "$REPO_DIR/lib/system-sleep.sh"

log_info "Sleep hooks check"
status=0
found=0
while IFS= read -r hook; do
  found=1
  name="$(basename "$hook")"
  target="$(sleep_hooks_dir)/$name"
  if ! sleep_hook_valid "$hook"; then
    log_err "config/system-sleep/$name is not executable or does not parse."
    status=1
  elif [[ ! -f "$target" ]]; then
    log_err "$name is not installed in $(sleep_hooks_dir)."
    log_info "   Fix: ./install.sh reinstall"
    status=1
  elif ! cmp -s "$hook" "$target" || [[ ! -x "$target" ]]; then
    log_err "$target differs from config/system-sleep/$name or is not executable."
    log_info "   Fix: ./install.sh reinstall   (it replaces the installed copy)"
    status=1
  else
    log_ok "$name is installed."
  fi
done < <(sleep_repo_hooks)

(( found )) || log_ok "No sleep hooks are declared."
exit "$status"
