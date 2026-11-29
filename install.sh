#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'
# One entry point for installing this repository, by hand or from Setupdots.
#
#   ./install.sh list                 show the profiles and groups
#   ./install.sh PROFILE              install a profile (core or full)
#   ./install.sh add apps             add the personal apps to what is installed
#   ./install.sh remove apps          stop installing and checking them
#   ./install.sh core add apps        both at once
#   ./install.sh reinstall            install again whatever is already selected
#   ./install.sh check [PROFILE]      prerequisite check only; changes nothing
#
# Day to day there are two more commands:
#   ./sync.sh                         re-apply config, themes, and plugins after a git pull or an edit
#   ./doctor.sh                       read-only health check
#
# Run from a terminal it asks for your sudo password once.
# Add --non-interactive for the unattended run that Setupdots uses: the same
# selection, never a prompt, and a private log. The option forms --profile,
# --with, --without, --list, and --check remain valid. Written for Bash 3.2.
REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
source "$REPO_DIR/lib/log.sh"

usage() { sed -n '4,21p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

profile='' with='' without='' packages='' log_dir=''
unattended=false check=false list=false readable=false
collecting=''
need_value() { [[ $# -ge 2 ]] || { log_err "Missing value for $1"; exit 2; }; }
add_word() { # LIST-NAME WORD: append to a comma-separated list
  local current
  eval "current=\$$1"
  eval "$1=\${current:+\$current,}\$2"
}
(($#)) || { usage; exit 0; }
while (($#)); do
  case "$1" in
    help|-h|--help) usage; exit 0 ;;
    list) list=true; readable=true; collecting='' ;;
    --list) list=true; collecting='' ;;  # tab-separated, for other programs
    check|--check) check=true; collecting='' ;;
    reinstall) collecting='' ;;  # no change to the selection; the steps run again
    add) collecting=with ;;
    remove) collecting=without ;;
    --non-interactive) unattended=true; collecting='' ;;
    --profile) need_value "$@"; profile="$2"; collecting=''; shift ;;
    --with) need_value "$@"; add_word with "$2"; collecting=''; shift ;;
    --without) need_value "$@"; add_word without "$2"; collecting=''; shift ;;
    --packages) need_value "$@"; packages="$2"; collecting=''; shift ;;
    --log-dir) need_value "$@"; log_dir="$2"; collecting=''; shift ;;
    -*) log_err "Unknown option: $1"; usage >&2; exit 2 ;;
    *)
      if [[ -n "$collecting" ]]; then add_word "$collecting" "$1"
      elif [[ -z "$profile" ]]; then profile="$1"
      else log_err "Unexpected word: $1 (a profile was already given: $profile)"; exit 2; fi ;;
  esac
  shift
done

# The unattended runner validates names and owns logs, locking, and --list.
runner=()
[[ "$list" != true ]] || runner+=(--list)
[[ "$check" != true ]] || runner+=(--check)
[[ "$unattended" != true ]] || runner+=(--non-interactive)
[[ -z "$profile" ]] || runner+=(--profile "$profile")
[[ -z "$with" ]] || runner+=(--with "$with")
[[ -z "$without" ]] || runner+=(--without "$without")
[[ -z "$packages" ]] || runner+=(--packages "$packages")
[[ -z "$log_dir" ]] || runner+=(--log-dir "$log_dir")
# Asking to add and remove the same group is a mistake, not a no-op.
old_ifs="$IFS"; IFS=','
for group in $with; do
  case ",$without," in *",$group,"*) IFS="$old_ifs"; log_err "add and remove name the same group: $group"; exit 2 ;; esac
done
IFS="$old_ifs"
if [[ "$list" == true || "$check" == true || "$unattended" == true ]]; then
  command -v python3 >/dev/null || { log_err 'Install Python 3 before using list, check, or the unattended installer.'; exit 4; }
  if [[ "$readable" == true && "${#runner[@]}" == 1 ]]; then
    listing="$(python3 -B "$REPO_DIR/scripts/unattended-install.py" --list)" || exit $?
    printf '%s\n' "$listing" | awk -F '\t' '
      $1 == "default" { fallback = $2 }
      $1 == "profile" { profiles = profiles sprintf("  %-10s %s%s\n", $2, ($3 == "" ? "(nothing optional)" : $3), ($2 == fallback ? "   [default]" : "")) }
      $1 == "group" { groups = groups sprintf("  %-10s %s\n", $2, $3) }
      END { printf "Profiles (a profile is a list of groups):\n%s\nGroups (add any with: ./install.sh add GROUP):\n%s", profiles, groups }'
    exit 0
  fi
  exec python3 -B "$REPO_DIR/scripts/unattended-install.py" "${runner[@]}"
fi

# Manual run: the same stages in this terminal, so sudo can ask for a password.
[[ -z "$log_dir" ]] || { log_err '--log-dir applies only with --non-interactive.'; exit 2; }
export DOTFILES_INSTALL_PROFILE="$profile" DOTFILES_INSTALL_WITH="${with//,/ }" \
  DOTFILES_INSTALL_WITHOUT="${without//,/ }" DOTFILES_INSTALL_PACKAGES="$packages"
bash "$REPO_DIR/scripts/install-stage.sh" record
# One password prompt for the whole run.
source "$REPO_DIR/lib/sudo-once.sh"
sudo_once
"$REPO_DIR/scripts/install-steps.sh"
"$REPO_DIR/doctor.sh"
