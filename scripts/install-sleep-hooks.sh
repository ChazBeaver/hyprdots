#!/usr/bin/env bash
# hyprdots/scripts/install-sleep-hooks.sh
# Install the hooks in config/system-sleep/ into
# /usr/lib/systemd/system-sleep/, which systemd-sleep runs before and after
# every suspend. Called by scripts/install-steps.sh; not meant to be run
# directly.
#
#   scripts/install-sleep-hooks.sh          install what is missing or different
#   scripts/install-sleep-hooks.sh --check  change nothing; exit 4 when an
#                                           unattended run could not install them
#
# A hook is installed only when it is executable and parses as Bash. Only
# files named hyprdots-* are written; other packages' hooks are never touched.
set -euo pipefail
IFS=$'\n\t'

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." &>/dev/null && pwd)"
source "$REPO_DIR/lib/log.sh"
source "$REPO_DIR/lib/system-sleep.sh"

check_only=false
case "${1:-}" in
  --check) check_only=true ;;
  '') ;;
  *) log_err "Usage: $0 [--check]"; exit 2 ;;
esac
[[ $# -le 1 ]] || exit 2

unattended=false
[[ "${DOTFILES_NONINTERACTIVE:-0}" == 1 ]] && unattended=true
sudo_cmd=(sudo)
[[ "$unattended" == true || "$check_only" == true ]] && sudo_cmd=(sudo -n)

while IFS= read -r hook; do
  name="$(basename "$hook")"
  if ! sleep_hook_valid "$hook"; then
    log_err "config/system-sleep/$name is not executable or does not parse; nothing was installed."
    exit 1
  fi
  target="$(sleep_hooks_dir)/$name"
  if cmp -s "$hook" "$target" && [[ -x "$target" ]]; then
    log_ok "Sleep hook up to date: $target"
    continue
  fi
  if [[ "$check_only" == true ]]; then
    "${sudo_cmd[@]}" -l -- install -m 0755 -- "$hook" "$target" >/dev/null 2>&1 || {
      log_err "Authorize installing the sleep hook $target first."; exit 4;
    }
    continue
  fi
  if ! "${sudo_cmd[@]}" install -m 0755 -- "$hook" "$target"; then
    [[ "$unattended" == true ]] && { log_err "Could not install $target without a password."; exit 4; }
    log_err "Could not install $target."
    exit 1
  fi
  log_ok "Installed sleep hook: $target"
done < <(sleep_repo_hooks)
