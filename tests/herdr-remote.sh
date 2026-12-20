#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
config="$repo/active/omarchy/.config/omarchy"
python3 -IB "$repo/tests/herdr-remote/check.py"
jq -e '[.bar.layout.right[].id] | index("jankeesvw.herdr") as $i |
  $i != null and .[$i + 1] == "chaz.herdr-remote"' "$config/shell.json" >/dev/null
omarchy plugin validate "$config/plugins/chaz.herdr-remote"

fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
export OMARCHY_PATH=/usr/share/omarchy HOME="$fixture"
export XDG_RUNTIME_DIR="$fixture/run" XDG_CONFIG_HOME="$fixture/config"
export XDG_CACHE_HOME="$fixture/cache" XDG_STATE_HOME="$fixture/state"
export QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME= QT_QUICK_BACKEND=software
unset WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE OMARCHY_LANGUAGE_FILE
mkdir -pm 700 "$fixture"/{run,config,cache,state,app,.local/bin}
ln -s "$OMARCHY_PATH"/shell/{Commons,Ui} "$fixture/app/"
ln -s "$config/plugins/chaz.herdr-remote" "$fixture/app/remote"
cp "$repo/tests/herdr-remote/Widget.qml" "$fixture/app/shell.qml"
export PATH="$fixture/.local/bin:$PATH"
cat > "$fixture/.local/bin/herdr-remote" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  'status --json')
    if [[ -e "$HOME/open" ]]; then
      printf '%s\n' '{"state":"on","target":"tester@10.1.2.3:22","address":"10.1.2.3","subnet":"10.1.2.0/24","interface":"en3","host":"demo","user":"tester","listeners":["10.1.2.3:22"],"boot":"disabled","awake":true}'
    else
      printf '%s\n' '{"state":"off","address":"10.1.2.3","subnet":"10.1.2.0/24","interface":"en3","host":"demo","user":"tester","listeners":[],"boot":"disabled","awake":false}'
    fi ;;
  on) touch "$HOME/open"; printf 'on\n' >> "$HOME/commands" ;;
  off) rm -f "$HOME/open"; printf 'off\n' >> "$HOME/commands" ;;
  *) exit 1 ;;
esac
STUB
cat > "$fixture/.local/bin/omarchy-notification-send" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$HOME/reminders"
STUB
cat > "$fixture/.local/bin/omarchy-shell" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$HOME/network"
STUB
chmod +x "$fixture/.local/bin/"*
if ! timeout 10 quickshell --path "$fixture/app" --no-color >"$fixture/log" 2>&1 ||
    ! grep -q HERDR_PASS "$fixture/log" || grep -Eq 'TypeError:|ReferenceError:|Error:' "$fixture/log"; then
  cat "$fixture/log" >&2
  exit 1
fi
[[ "$(cat "$HOME/commands")" == $'on\noff' ]]
grep -Fxq -- '-u normal Herdr SSH is on Super + Ctrl + I toggles Stay Awake.' "$HOME/reminders"
grep -Fxq -- '-u normal SSH port 22 is closed Super + Ctrl + I toggles Stay Awake.' "$HOME/reminders"
grep -Fxq 'shell summon omarchy.network {}' "$HOME/network"
[[ ! -e "$HOME/.local/state/omarchy/indicators/stay-awake" ]]
printf 'PASS: Herdr SSH button, safe status, and manual Stay Awake reminders\n'
