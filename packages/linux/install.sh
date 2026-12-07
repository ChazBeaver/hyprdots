#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-${(%):-%N}}")" &>/dev/null && pwd)"

read_manifest() {
  local file="$1"
  awk '{ sub(/#.*/, ""); gsub(/^[[:space:]]+|[[:space:]]+$/, ""); if (length) print }' "$file"
}

source "$SCRIPT_DIR/../../lib/selection.sh"
apps_status=0
hypr_selection_has_group apps || apps_status=$?
(( apps_status < 2 )) || exit 2

# Required packages belong to the always-installed desktop (required.txt), so
# every profile installs them; only missing ones join the transaction.
pacman_packages=()
while IFS= read -r package; do
  [[ -n "$package" ]] || continue
  pacman -Q "$package" >/dev/null 2>&1 || pacman_packages+=("$package")
done < <(read_manifest "$SCRIPT_DIR/required.txt")
aur_packages=()
if (( apps_status == 0 )); then
  mapfile -t apps_pacman < <(read_manifest "$SCRIPT_DIR/pacman.txt")
  mapfile -t aur_packages < <(read_manifest "$SCRIPT_DIR/aur.txt")
  pacman_packages+=(${apps_pacman[@]+"${apps_pacman[@]}"})
elif (( ${#pacman_packages[@]} == 0 )); then
  printf '%s\n' 'The apps group is not selected and required packages are present; nothing to install.'
  exit 0
fi

case "${1:-}" in
  --check) check_only=true ;;
  '') check_only=false ;;
  *) printf 'Usage: %s [--check]\n' "$0" >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || exit 2
if [[ "${DOTFILES_NONINTERACTIVE:-0}" == 1 || "$check_only" == true ]]; then
  source "$SCRIPT_DIR/../../lib/unattended.sh"
  unattended_linux_ready
  if (( ${#pacman_packages[@]} )); then
    sudo -n -l -- "$(command -v pacman)" -S --needed --noconfirm -- "${pacman_packages[@]}" >/dev/null || {
      printf '%s\n' 'Authorize unattended pacman installation first.' >&2; exit 4;
    }
  fi
  if (( ${#aur_packages[@]} )); then
    command -v yay >/dev/null || { printf '%s\n' 'Install yay first.' >&2; exit 4; }
  fi
  [[ "$check_only" != true ]] || exit 0
  (( ${#pacman_packages[@]} == 0 )) || sudo -n pacman -S --needed --noconfirm -- "${pacman_packages[@]}"
  (( ${#aur_packages[@]} == 0 )) || yay -S --needed --noconfirm --sudoflags=-n --nosudoloop -- "${aur_packages[@]}"
  for package in "${pacman_packages[@]}" "${aur_packages[@]}"; do pacman -Q "$package" >/dev/null; done
  exit 0
fi

if (( ${#pacman_packages[@]} )); then
  omarchy pkg add "${pacman_packages[@]}"
fi

if (( ${#aur_packages[@]} )); then
  omarchy pkg aur add "${aur_packages[@]}"
fi

for package in "${pacman_packages[@]}" "${aur_packages[@]}"; do
  pacman -Q "$package" >/dev/null
done
