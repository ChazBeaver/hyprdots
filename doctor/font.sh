#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'
# hyprdots/doctor/font.sh
# Read-only: the declared monospace font is installed and selected (ADR-0002).

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-${(%):-%N}}")/.." &>/dev/null && pwd)"
source "$REPO_DIR/lib/log.sh"
source "$REPO_DIR/lib/font.sh"

desired="$(font_desired)" || exit 1
drift=0

if ! font_installed "$desired"; then
  log_err "Font is not installed: $desired (run ./install.sh)"
  exit 1
fi

current="$(font_current)"
if [[ "$current" != "$desired" ]]; then
  log_err "Monospace font is ${current:-unset}, expected $desired (run ./sync.sh)"
  drift=1
fi

ghostty="$HOME/.config/ghostty/config"
if [[ -f "$ghostty" ]]; then
  ghostty_family="$(sed -n '/^[[:space:]]*font-family[[:space:]]*=/{s/^[[:space:]]*font-family[[:space:]]*=[[:space:]]*"\{0,1\}\([^"]*\)"\{0,1\}[[:space:]]*$/\1/p;q;}' "$ghostty")"
  if [[ "$ghostty_family" != "$desired" ]]; then
    log_err "Ghostty font-family is ${ghostty_family:-unset}, expected $desired ($(realpath -- "$ghostty"))"
    drift=1
  fi
fi

if (( drift )); then exit 1; fi
log_ok "Monospace font is $desired"
