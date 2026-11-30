#!/usr/bin/env bash
# hyprdots/lib/udev.sh
# Helpers for the device rules in config/udev/. Source this; do not execute.
# HYPRDOTS_UDEV_DIR replaces /etc/udev/rules.d/ for fixtures.

# udev_rules_dir: where installed rules live.
udev_rules_dir() {
  printf '%s\n' "${HYPRDOTS_UDEV_DIR:-/etc/udev/rules.d}"
}

# udev_repo_rules: the rule files this repository ships, one path per line.
# Names are validated so a stray file can never become a path outside the
# rules directory.
udev_repo_rules() {
  local rule name
  for rule in "$REPO_DIR"/config/udev/*.rules; do
    [[ -f "$rule" ]] || continue
    name="$(basename "$rule")"
    [[ "$name" =~ ^[0-9]{2}-[a-z0-9-]+\.rules$ ]] || { printf 'Ignoring badly named rule file: %s\n' "$name" >&2; continue; }
    printf '%s\n' "$rule"
  done
}

# udev_rule_valid FILE: udev's own checker accepts it, style issues included.
udev_rule_valid() {
  udevadm verify "$1" >/dev/null 2>&1
}
