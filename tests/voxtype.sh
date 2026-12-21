#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'
REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$REPO_DIR/lib/log.sh"
source "$REPO_DIR/lib/manifest.sh"
source "$REPO_DIR/lib/link.sh"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
export HOME="$fixture/home" PATH="$fixture/bin:$PATH"
export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share"
export HYPRDOTS_SELECTION_FILE="$fixture/selection" HYPRDOTS_OFFLINE=0
export XDG_RUNTIME_DIR="$fixture/runtime" TRACE="$fixture/trace"
unset HYPR_SEL_PROFILE HYPRDOTS_SELECTION_PENDING DBUS_SESSION_BUS_ADDRESS WAYLAND_DISPLAY
mkdir -p "$HOME" "$fixture/bin" "$XDG_RUNTIME_DIR"
LINKS_MANIFEST="$fixture/links.tsv"
RETIRED_LINKS="$fixture/retired"
awk -F '\t' '$3 == "apps"' "$REPO_DIR/config/links.tsv" > "$LINKS_MANIFEST"
[[ "$(wc -l < "$LINKS_MANIFEST")" == 3 ]]
config="$XDG_CONFIG_HOME/voxtype/config.toml"
runner="$REPO_DIR/scripts/voxtype.sh"
: > "$TRACE"
cat > "$fixture/bin/stub" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
tool="${0##*/}"
printf '%s %s\n' "$tool" "$*" >> "$TRACE"
models="$XDG_DATA_HOME/voxtype/models"
case "$tool $*" in
  'voxtype setup vad') mkdir -p "$models"; echo vad > "$models/ggml-silero-vad.bin" ;;
  'omarchy install dictation voxtype')
    grep -q 'model = "medium.en"' "$XDG_CONFIG_HOME/voxtype/config.toml"
    [[ -s "$models/ggml-silero-vad.bin" ]]
    echo whisper > "$models/ggml-medium.en.bin"
    touch "$HOME/active" ;;
  'omarchy default dictation') echo voxtype ;;
  'voxtype status') echo "${PHASE:-idle}" ;;
  'voxtype config validate-selection'*) ;;
  'systemctl --user is-active '*|'systemctl --user is-enabled '*) test -f "$HOME/active" ;;
  'systemctl --user show voxtype.service -p NeedDaemonReload --value') echo "${RELOAD:-no}" ;;
  'systemctl --user show voxtype.service -p PrivateNetwork '*)
    printf '%s\n' "PrivateNetwork=${PRIVATE:-yes}" RestrictAddressFamilies=AF_UNIX NoNewPrivileges=yes LimitCORE=0 UMask=0077 NeedDaemonReload=no ;;
  'systemctl --user daemon-reload'|'systemctl --user restart voxtype.service') ;;
  *) echo "Unexpected call: $tool $*" >&2; exit 99 ;;
esac
STUB
chmod +x "$fixture/bin/stub"
for tool in voxtype omarchy systemctl wtype pactl; do ln -s stub "$fixture/bin/$tool"; done
printf 'profile=core\n' > "$HYPRDOTS_SELECTION_FILE"
(install_manifest)
for mode in install sync check; do bash "$runner" "$mode"; done
[[ ! -s "$TRACE" && ! -e "$XDG_CONFIG_HOME/voxtype" ]]
printf 'profile=full\n' > "$HYPRDOTS_SELECTION_FILE"
(install_manifest)
bash "$runner" install
bash "$REPO_DIR/doctor/voxtype.sh"
[[ "$(stat -c %a "$config")" == 600 ]]
python3 -IB - "$config" <<'PY'
from pathlib import Path
import sys
import tomllib
path = Path(sys.argv[1])
settings = tomllib.loads(path.read_text())
assert settings["whisper"]["mode"] == "local" and settings["whisper"]["model"] == "medium.en"
assert settings["vad"] == {"backend": "whisper", "enabled": True}
assert not settings["audio"]["pause_media"] and not settings["history"]["enabled"]
assert not settings["meeting"]["detect"]["enabled"] and not settings["hotkey"]["enabled"]
assert settings["audio"]["max_duration_secs"] == 60
assert not settings["output"]["auto_submit"] and not settings["output"]["fallback_to_clipboard"]
assert not settings["output"]["keep_undelivered_text"] and not settings["audio"]["keep_failed_recordings"]
assert "initial_prompt" not in settings["whisper"]
assert "replacements" not in settings["text"]
assert settings["output"]["pre_recording_command"] == '"$HOME/.local/bin/hyprdots-voxtype-media" </dev/null >/dev/null 2>&1 &'
PY
: > "$TRACE"
bash "$runner" sync
! grep -Eq 'restart|install dictation|setup vad' "$TRACE"
sed -i -e '/^\[whisper\]$/a initial_prompt = "fixture hint"' \
  -e 's/^pause_media = false/pause_media = true/' "$config"
printf '\n[text.replacements]\nexample = "Fixture"\n[custom]\nkeep = "untouched" # comment\n' >> "$config"
cp "$config" "$fixture/drift"
expect_failure() {
  if "$@" > "$fixture/failed" 2>&1; then log_err "Unexpected success: $*"; exit 1; fi
}
expect_failure bash "$runner" check
PHASE=recording expect_failure bash "$runner" sync
cmp "$config" "$fixture/drift"
bash "$runner" sync
grep -Fxq 'systemctl --user restart voxtype.service' "$TRACE"
grep -Fxq 'initial_prompt = "fixture hint"' "$config"
grep -Fxq 'keep = "untouched" # comment' "$config"
grep -Fxq 'example = "Fixture"' "$config"
bash "$runner" check
PRIVATE=no expect_failure bash "$runner" check
mv "$config" "$fixture/foreign"
ln -s "$fixture/foreign" "$config"
expect_failure bash "$runner" sync
unlink "$config"
sed 's/^pre_recording_command = .*/pre_recording_command = "other"/' "$fixture/foreign" > "$config"
expect_failure bash "$runner" sync
grep -Fxq 'pre_recording_command = "other"' "$config"
printf 'README.md\t.config/demo\tunknown\n' > "$LINKS_MANIFEST"
expect_failure manifest_each link_item
# Verify privacy rules in an isolated index, including nested copies of HOME.
git init -q "$fixture/ignore"
cp "$REPO_DIR/.gitignore" "$fixture/ignore/"
for path in config/voxtype/{config.toml,vocabulary.toml,session.wav,history.jsonl,models/model.bin} \
    active/omarchy/.config/voxtype/config.toml .local/{state,share}/voxtype/private .cache/voxtype/test; do
  git -C "$fixture/ignore" check-ignore -q --no-index "$path"
done
for path in config/voxtype/{settings.toml,90-hyprdots-local.conf,shortcuts.lua}; do
  if git -C "$fixture/ignore" check-ignore -q --no-index "$path"; then exit 1; fi
done
python3 -IB "$REPO_DIR/tests/voxtype/media.py"
log_ok "Voxtype selection, privacy, settings merge, service checks and playback passed"
