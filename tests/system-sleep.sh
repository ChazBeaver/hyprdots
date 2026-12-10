#!/usr/bin/env bash
# Sleep hooks: installed only when valid and different, never touching other
# packages' hooks, checked by doctor, authorized before an unattended run, and
# the audio hook restarts PipeWire only after a resume. No real sudo,
# systemd-run, or /usr/lib is used.
set -euo pipefail
IFS=$'\n\t'

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

repo="$fixture/repo"
mkdir -p "$repo/scripts" "$repo/lib" "$repo/doctor" "$repo/config/system-sleep"
cp "$REPO_DIR/scripts/install-sleep-hooks.sh" "$repo/scripts/"
cp "$REPO_DIR/doctor/system-sleep.sh" "$repo/doctor/"
cp "$REPO_DIR/lib/system-sleep.sh" "$REPO_DIR/lib/log.sh" "$repo/lib/"
cp -p "$REPO_DIR/config/system-sleep/"* "$repo/config/system-sleep/"

# sudo runs the command unless a password would be needed (NO_SUDO=1).
bin="$fixture/bin"; mkdir -p "$bin"
cat > "$bin/sudo" <<STUB
#!/bin/sh
if [ "\$1" = -n ]; then shift; [ "\${NO_SUDO:-0}" = 1 ] && exit 1; fi
if [ "\$1" = -l ]; then exit 0; fi
echo "sudo \$*" >> "$fixture/calls"
exec "\$@"
STUB
chmod +x "$bin/sudo"

hooks="$fixture/usr/lib/systemd/system-sleep"
mkdir -p "$hooks"
printf '#!/bin/sh\n' > "$hooks/other-package"
run() { PATH="$bin:$PATH" HYPRDOTS_SLEEP_DIR="$hooks" bash "$repo/$1" "${@:2}" > "$fixture/output" 2>&1; }
name=hyprdots-audio-resume

# Doctor fails while the hook is missing.
if run doctor/system-sleep.sh; then fail 'doctor passed with the hook missing'; fi
grep -q 'not installed' "$fixture/output" || fail 'doctor did not say the hook is missing'

# --check changes nothing; unattended without sudo it stops with exit 4.
run scripts/install-sleep-hooks.sh --check || fail '--check failed with sudo available'
[[ ! -e "$hooks/$name" ]] || fail '--check installed the hook'
status=0; NO_SUDO=1 DOTFILES_NONINTERACTIVE=1 run scripts/install-sleep-hooks.sh || status=$?
[[ $status -eq 4 ]] || fail "unattended install without sudo exited $status, not 4"

# Install, executable, identical; other hooks untouched; a second run is a no-op.
run scripts/install-sleep-hooks.sh || fail 'install failed'
[[ -x "$hooks/$name" ]] && cmp -s "$repo/config/system-sleep/$name" "$hooks/$name" || fail 'hook not installed as shipped'
[[ "$(cat "$hooks/other-package")" == '#!/bin/sh' ]] || fail 'another package hook was changed'
: > "$fixture/calls"
run scripts/install-sleep-hooks.sh || fail 'repeat install failed'
[[ ! -s "$fixture/calls" ]] || fail 'repeat install wrote again'
run doctor/system-sleep.sh || fail 'doctor failed with the hook installed'

# Drift is reported; a broken hook is refused.
printf '# edited\n' >> "$hooks/$name"
if run doctor/system-sleep.sh; then fail 'doctor passed with a changed hook'; fi
printf 'if then\n' >> "$repo/config/system-sleep/$name"
if run scripts/install-sleep-hooks.sh; then fail 'a hook that does not parse was installed'; fi

# The audio hook: nothing before sleep; after resume, one delayed user restart
# for each runtime directory with a PipeWire socket.
cat > "$bin/systemd-run" <<STUB
#!/bin/sh
echo "systemd-run \$*" >> "$fixture/runs"
STUB
cat > "$bin/id" <<'STUB'
#!/bin/sh
[ "$1" = -nu ] && [ "$2" = 1000 ] && { echo someone; exit 0; }
exit 1
STUB
chmod +x "$bin/systemd-run" "$bin/id"
hook="$fixture/hook"
sed "s#/run/user/#$fixture/run/user/#" "$REPO_DIR/config/system-sleep/$name" > "$hook"
mkdir -p "$fixture/run/user/1000" "$fixture/run/user/1001"
python3 -I -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$fixture/run/user/1000/pipewire-0"
PATH="$bin:$PATH" bash "$hook" pre suspend || fail 'hook failed before sleep'
[[ ! -e "$fixture/runs" ]] || fail 'hook acted before sleep'
PATH="$bin:$PATH" bash "$hook" post suspend || fail 'hook failed after resume'
[[ "$(wc -l < "$fixture/runs")" -eq 1 ]] || fail 'hook did not schedule exactly one restart'
grep -q -- '--no-block' "$fixture/runs" && grep -q -- '--on-active=5' "$fixture/runs" || fail 'restart is not deferred past the thaw'
grep -q -- '--machine=someone@.host try-restart pipewire.service pipewire-pulse.service wireplumber.service' "$fixture/runs" ||
  fail 'hook does not restart the three audio services for the PipeWire user'

printf '%s\n' 'PASS: sleep hooks install, doctor, unattended authorization, and the post-resume audio restart'
