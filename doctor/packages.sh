#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-${(%):-%N}}")/.." &>/dev/null && pwd)"
source "$REPO_DIR/lib/log.sh"
source "$REPO_DIR/lib/detect.sh"
source "$REPO_DIR/lib/selection.sh"
assert_linux

read_manifest() {
  awk '{ sub(/#.*/, ""); gsub(/^[[:space:]]+|[[:space:]]+$/, ""); if (length) print }' "$1"
}

mapfile -t required < <(read_manifest "$REPO_DIR/packages/linux/required.txt")
mapfile -t apps < <(
  read_manifest "$REPO_DIR/packages/linux/pacman.txt"
  read_manifest "$REPO_DIR/packages/linux/aur.txt"
)
# Ownership checks cover every package Hyprdots declares.
declared=(${required[@]+"${required[@]}"} ${apps[@]+"${apps[@]}"})

drift=0
for package in ${required[@]+"${required[@]}"}; do
  if ! pacman -Q "$package" >/dev/null 2>&1; then
    log_err "Missing required desktop package: $package (run ./install.sh)"
    drift=1
  fi
done
apps_status=0
hypr_selection_has_group apps || apps_status=$?
(( apps_status < 2 )) || exit 1
if (( apps_status == 0 )); then
  for package in ${apps[@]+"${apps[@]}"}; do
    if ! pacman -Q "$package" >/dev/null 2>&1; then
      log_err "Missing declared package: $package"
      drift=1
    fi
  done
else
  log_info "The apps group is not selected on this machine; installed-package check skipped."
fi

omarchy_manifest="/usr/share/omarchy/install/omarchy-base.packages"
if [[ ! -r "$omarchy_manifest" ]]; then
  log_err "Missing Quattro package manifest: $omarchy_manifest"
  drift=1
else
  duplicates="$(comm -12 <(printf '%s\n' "${declared[@]}" | sort -u) <(read_manifest "$omarchy_manifest" | sort -u))"
  if [[ -n "$duplicates" ]]; then
    log_err "Packages duplicated from Omarchy's base manifest:"
    sed 's/^/  /' <<< "$duplicates"
    drift=1
  fi
fi

appdots_dir="${APP_DOTS_DIR:-}"
if [[ -z "$appdots_dir" && -r "$HOME/.dotfiles-env.sh" ]]; then
  appdots_dir="$(sed -n 's/^export APP_DOTS_DIR="\{0,1\}\([^" ]*\)"\{0,1\}$/\1/p' "$HOME/.dotfiles-env.sh" | tail -1)"
fi
if [[ -n "$appdots_dir" && -x "$appdots_dir/install.sh" ]]; then
  # Appdots publishes every package its groups declare through --list.
  appdots_packages="$("$appdots_dir/install.sh" --list 2>/dev/null | awk -F '\t' '$1 == "packages" { n = split($3, names, " "); for (i = 1; i <= n; i++) print names[i] }' | sort -u)"
  if [[ -z "$appdots_packages" ]]; then
    log_err "Could not read appdots' package list (its ./install.sh --list); ownership overlap was not checked."
    drift=1
  fi
  overlap="$(
    comm -12 <(printf '%s\n' "${declared[@]}" | sort -u) <(printf '%s\n' "$appdots_packages")
  )"
  if [[ -n "$overlap" ]]; then
    log_err "Packages also owned by appdots:"
    sed 's/^/  /' <<< "$overlap"
    drift=1
  fi
fi

if (( drift )); then exit 1; fi
log_ok "Declared personal packages are consistent with no ownership overlap"
