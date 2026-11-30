#!/usr/bin/env bash
# hyprdots/scripts/install-udev-rules.sh
# Install the device rules in config/udev/ into /etc/udev/rules.d/, so the
# signed-in user can reach devices such as the ZSA keyboard (for flashing it
# from Chromium or Keymapp). Called by scripts/install-steps.sh; not meant to
# be run directly.
#
#   scripts/install-udev-rules.sh          install what is missing or different
#   scripts/install-udev-rules.sh --check  change nothing; exit 4 when an
#                                          unattended run could not install them
#
# A rule is installed only after `udevadm verify` accepts it. Files in
# /etc/udev/rules.d/ that this repository does not ship are never touched.
set -euo pipefail
IFS=$'\n\t'

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." &>/dev/null && pwd)"
source "$REPO_DIR/lib/log.sh"
source "$REPO_DIR/lib/udev.sh"

check_only=false
case "${1:-}" in
  --check) check_only=true ;;
  '') ;;
  *) log_err "Usage: $0 [--check]"; exit 2 ;;
esac
[[ $# -le 1 ]] || exit 2

command -v udevadm >/dev/null 2>&1 || { log_err 'udevadm is missing; device rules cannot be installed.'; exit 4; }

unattended=false
[[ "${DOTFILES_NONINTERACTIVE:-0}" == 1 ]] && unattended=true
sudo_cmd=(sudo)
[[ "$unattended" == true || "$check_only" == true ]] && sudo_cmd=(sudo -n)

changed=0
while IFS= read -r rule; do
  name="$(basename "$rule")"
  if ! udev_rule_valid "$rule"; then
    log_err "config/udev/$name does not pass udevadm verify; nothing was installed."
    exit 1
  fi
  target="$(udev_rules_dir)/$name"
  if cmp -s "$rule" "$target"; then
    log_ok "Device rule up to date: $target"
    continue
  fi
  if [[ "$check_only" == true ]]; then
    "${sudo_cmd[@]}" -l -- install -m 0644 -- "$rule" "$target" >/dev/null 2>&1 || {
      log_err "Authorize installing the device rule $target first."; exit 4;
    }
    continue
  fi
  if ! "${sudo_cmd[@]}" install -m 0644 -- "$rule" "$target"; then
    [[ "$unattended" == true ]] && { log_err "Could not install $target without a password."; exit 4; }
    log_err "Could not install $target."
    exit 1
  fi
  log_ok "Installed device rule: $target"
  changed=1
done < <(udev_repo_rules)

if [[ "$check_only" == true ]]; then
  exit 0
fi
if (( changed )); then
  # Load the new rules and apply them to devices already plugged in. If a
  # device still refuses access, unplugging and replugging it applies them too.
  "${sudo_cmd[@]}" udevadm control --reload-rules || log_warn 'Could not reload udev rules; they take effect after a reboot.'
  "${sudo_cmd[@]}" udevadm trigger --action=change --subsystem-match=usb --subsystem-match=hidraw ||
    log_warn 'Could not apply the rules to connected devices; unplug and replug them.'
fi
