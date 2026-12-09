#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'
# Omarchy shell settings (ADR-0003): lib/shell-settings.sh's merge,
# doctor/shell-settings.sh, and ./sync.sh --keep-shell, on fixture files.

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." &>/dev/null && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

export HOME="$fixture/home"
export SHELL_SETTINGS_FILE="$fixture/repo/shell.json"
export SHELL_LIVE_FILE="$HOME/.config/omarchy/shell.json"
mkdir -p "$fixture/repo" "$HOME/.config/omarchy"
want='{"bar":{"right":[{"id":"a"},{"id":"b"}]},"dock":{"visibility":"off"}}'
jq . <<< "$want" > "$SHELL_SETTINGS_FILE"

run() { REPO_DIR="$REPO_DIR" bash -c 'source "$REPO_DIR/lib/log.sh"; source "$REPO_DIR/lib/shell-settings.sh"; '"$1"; }
doctor() { bash "$REPO_DIR/doctor/shell-settings.sh" > "$fixture/doctor.out" 2>&1; }
live() { jq -c "$1" "$SHELL_LIVE_FILE"; }

# The legacy link becomes Omarchy's own private file with the same content.
ln -s "$SHELL_SETTINGS_FILE" "$SHELL_LIVE_FILE"
doctor && fail "doctor accepted a linked shell.json"
grep -q 'is a link' "$fixture/doctor.out" || fail "doctor did not name the link"
run sync_shell_settings >/dev/null || fail "sync failed on the legacy link"
[[ -f "$SHELL_LIVE_FILE" && ! -L "$SHELL_LIVE_FILE" ]] || fail "sync left the link in place"
[[ "$(stat -c '%a' "$SHELL_LIVE_FILE")" == 600 ]] || fail "converted file is not private"
cmp -s "$SHELL_SETTINGS_FILE" "$SHELL_LIVE_FILE" || fail "converted file changed content"
doctor || fail "doctor rejected matching settings: $(cat "$fixture/doctor.out")"

# Omarchy rewrites the file: hyprdots values return, Omarchy's extra keys stay,
# and an array is one setting, replaced whole.
printf '%s\n' '{"bar":{"right":[{"id":"b"},{"id":"a"}],"tray":[]},"dock":{"visibility":"hidden","position":"bottom"}}' > "$SHELL_LIVE_FILE"
chmod 600 "$SHELL_LIVE_FILE"
doctor && fail "doctor accepted drifted settings"
grep -q 'dock.visibility is "hidden" on screen, "off" in hyprdots' "$fixture/doctor.out" || fail "doctor did not name the dock drift"
grep -q 'Shell setting bar.right' "$fixture/doctor.out" || fail "doctor did not name the array drift"
grep -q 'sync.sh --keep-shell' "$fixture/doctor.out" || fail "doctor did not name the keep command"
run sync_shell_settings >/dev/null || fail "sync failed on drift"
[[ "$(live .dock.visibility)" == '"off"' ]] || fail "sync did not restore dock.visibility"
[[ "$(live '[.bar.right[].id]')" == '["a","b"]' ]] || fail "sync did not replace the array whole"
[[ "$(live .dock.position)" == '"bottom"' && "$(live .bar.tray)" == '[]' ]] || fail "sync dropped Omarchy-only keys"
[[ "$(stat -c '%a' "$SHELL_LIVE_FILE")" == 600 ]] || fail "sync changed the file mode"
doctor || fail "doctor rejected settings after sync"
before="$(stat -c '%i' "$SHELL_LIVE_FILE")"
run sync_shell_settings >/dev/null || fail "second sync failed"
[[ "$(stat -c '%i' "$SHELL_LIVE_FILE")" == "$before" ]] || fail "sync rewrote an unchanged file"

# Keep copies on-screen values into hyprdots, but never adds Omarchy-only keys
# or drops a setting that is missing on screen.
jq '.dock.visibility = "always" | .bar.right = [{"id":"c"}] | del(.bar)' "$SHELL_LIVE_FILE" > "$fixture/live.new"
mv "$fixture/live.new" "$SHELL_LIVE_FILE"
"$REPO_DIR/sync.sh" --keep-shell > "$fixture/keep.out" 2>&1 || fail "keep failed: $(cat "$fixture/keep.out")"
[[ "$(jq -c .dock "$SHELL_SETTINGS_FILE")" == '{"visibility":"always"}' ]] || fail "keep did not copy the dock value or added position"
[[ "$(jq -c '[.bar.right[].id]' "$SHELL_SETTINGS_FILE")" == '["a","b"]' ]] || fail "keep dropped a setting missing on screen"
grep -q 'Not on screen' "$fixture/keep.out" || fail "keep did not warn about the missing setting"
jq . "$SHELL_SETTINGS_FILE" | cmp -s - "$SHELL_SETTINGS_FILE" || fail "keep did not write jq formatting"
"$REPO_DIR/sync.sh" --keep-shell --extra >/dev/null 2>&1 && fail "sync accepted extra arguments"

# A missing file is created; a foreign link is refused and left alone.
rm "$SHELL_LIVE_FILE"
run sync_shell_settings >/dev/null || fail "sync did not create a missing file"
cmp -s <(jq -S . "$SHELL_SETTINGS_FILE") <(jq -S . "$SHELL_LIVE_FILE") || fail "created file does not match hyprdots"
rm "$SHELL_LIVE_FILE"; printf '{}\n' > "$fixture/foreign.json"; ln -s "$fixture/foreign.json" "$SHELL_LIVE_FILE"
run sync_shell_settings >/dev/null 2>&1 && fail "sync replaced a foreign link"
[[ -L "$SHELL_LIVE_FILE" && "$(cat "$fixture/foreign.json")" == '{}' ]] || fail "sync touched the foreign link"

printf 'PASS: shell settings merge, drift report, keep, legacy link conversion, and foreign link refusal\n'
