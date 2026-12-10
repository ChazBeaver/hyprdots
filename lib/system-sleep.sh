#!/usr/bin/env bash
# hyprdots/lib/system-sleep.sh
# Helpers for the sleep hooks in config/system-sleep/. Source this; do not
# execute. HYPRDOTS_SLEEP_DIR replaces /usr/lib/systemd/system-sleep/ for
# fixtures.

# sleep_hooks_dir: where systemd-sleep runs hooks from. systemd reads only
# this directory; Omarchy installs its own hooks there too.
sleep_hooks_dir() {
  printf '%s\n' "${HYPRDOTS_SLEEP_DIR:-/usr/lib/systemd/system-sleep}"
}

# sleep_repo_hooks: the hooks this repository ships, one path per line. Names
# must start with hyprdots- so they never replace another package's hook.
sleep_repo_hooks() {
  local hook name
  for hook in "$REPO_DIR"/config/system-sleep/*; do
    [[ -f "$hook" ]] || continue
    name="$(basename "$hook")"
    [[ "$name" =~ ^hyprdots-[a-z0-9-]+$ ]] || { printf 'Ignoring badly named sleep hook: %s\n' "$name" >&2; continue; }
    printf '%s\n' "$hook"
  done
}

# sleep_hook_valid FILE: executable in the repository and parses as Bash.
sleep_hook_valid() {
  [[ -x "$1" ]] && bash -n "$1" 2>/dev/null
}
