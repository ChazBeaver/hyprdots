#!/usr/bin/env bash
# hyprdots/doctor/udev-rules.sh
# Read-only: every device rule in config/udev/ is installed in
# /etc/udev/rules.d/ exactly as shipped, and udev accepts it.
set -euo pipefail
IFS=$'\n\t'

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." &>/dev/null && pwd)"
source "$REPO_DIR/lib/log.sh"
source "$REPO_DIR/lib/udev.sh"

log_info "Device rules check"
if ! command -v udevadm >/dev/null 2>&1; then
  log_err "udevadm is missing; device rules cannot be checked."
  exit 1
fi

status=0
found=0
while IFS= read -r rule; do
  found=1
  name="$(basename "$rule")"
  target="$(udev_rules_dir)/$name"
  if ! udev_rule_valid "$rule"; then
    log_err "config/udev/$name does not pass udevadm verify."
    status=1
  elif [[ ! -f "$target" ]]; then
    log_err "$name is not installed in $(udev_rules_dir)."
    log_info "   Fix: ./install.sh reinstall"
    status=1
  elif ! cmp -s "$rule" "$target"; then
    log_err "$target differs from config/udev/$name."
    log_info "   Fix: ./install.sh reinstall   (it replaces the installed copy)"
    status=1
  else
    log_ok "$name is installed and valid."
  fi
done < <(udev_repo_rules)

(( found )) || log_ok "No device rules are declared."
exit "$status"
