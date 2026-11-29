#!/usr/bin/env bash
# lib/sudo-once.sh
# Ask for the sudo password once for a manual install, then keep that
# authorization alive until the installer exits, so a long package run does not
# prompt again. Source this; do not execute. Bash 3.2 compatible.
#
# Does nothing when sudo is absent or already usable without a prompt (for
# example when Setupdots asked first). Never stores or reads the password.

sudo_once() {
  command -v sudo >/dev/null 2>&1 || return 0
  if ! sudo -n true 2>/dev/null; then
    printf '%s\n' 'Installing needs administrator rights. You will be asked for your password once.'
    sudo -v || { printf '%s\n' 'Continuing without administrator rights; steps that need them will ask or fail.' >&2; return 0; }
  fi
  # Refresh the authorization while this installer is running, then stop.
  ( nap=''
    trap 'kill "$nap" 2>/dev/null; exit 0' TERM
    while kill -0 "$$" 2>/dev/null; do
      sleep 50 &
      nap=$!
      wait "$nap" || exit 0
      sudo -n -v 2>/dev/null || exit 0
    done ) </dev/null >/dev/null 2>&1 &
  SUDO_ONCE_PID=$!
  trap 'kill "$SUDO_ONCE_PID" 2>/dev/null || true' EXIT
}
