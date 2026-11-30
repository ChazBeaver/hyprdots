#!/usr/bin/env bash
# Device rules: installed only when valid and different, reloaded after a
# change, never touching foreign rules, checked by doctor, and authorized
# before an unattended run. No real sudo, udevadm, or /etc is used.
set -euo pipefail
IFS=$'\n\t'

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

# A copy of the repository pieces the step uses, so rules can be changed freely.
repo="$fixture/repo"
mkdir -p "$repo/scripts" "$repo/lib" "$repo/doctor" "$repo/config/udev"
cp "$REPO_DIR/scripts/install-udev-rules.sh" "$repo/scripts/"
cp "$REPO_DIR/doctor/udev-rules.sh" "$repo/doctor/"
cp "$REPO_DIR/lib/udev.sh" "$REPO_DIR/lib/log.sh" "$repo/lib/"
cp "$REPO_DIR/config/udev/"*.rules "$repo/config/udev/"

# Stand-ins: udevadm rejects any file containing BROKEN; sudo runs the command
# unless a password would be needed (NO_SUDO=1 makes `sudo -n` fail).
bin="$fixture/bin"; mkdir -p "$bin"
cat > "$bin/udevadm" <<STUB
#!/bin/sh
echo "udevadm \$*" >> "$fixture/calls"
[ "\$1" = verify ] || exit 0
! grep -q BROKEN "\$2"
STUB
cat > "$bin/sudo" <<STUB
#!/bin/sh
if [ "\$1" = -n ]; then shift; [ "\${NO_SUDO:-0}" = 1 ] && exit 1; fi
if [ "\$1" = -l ]; then exit 0; fi
echo "sudo \$*" >> "$fixture/calls"
exec "\$@"
STUB
chmod +x "$bin/udevadm" "$bin/sudo"

rules="$fixture/etc/udev/rules.d"
mkdir -p "$rules"
printf 'not ours\n' > "$rules/70-other.rules"
run() { PATH="$bin:$PATH" HYPRDOTS_UDEV_DIR="$rules" bash "$repo/$1" "${@:2}" > "$fixture/output" 2>&1; }
name="$(basename "$(ls "$repo/config/udev/"*.rules | head -1)")"

# The shipped rules pass udev's real checker where it exists.
if command -v udevadm >/dev/null 2>&1; then
  for rule in "$REPO_DIR"/config/udev/*.rules; do
    udevadm verify "$rule" >/dev/null 2>&1 || fail "$(basename "$rule") does not pass udevadm verify"
  done
fi
grep -q 'ATTRS{idVendor}=="3297"' "$repo/config/udev/50-zsa.rules" && grep -q 'TAG+="uaccess"' "$repo/config/udev/50-zsa.rules" ||
  fail 'the ZSA rule does not grant the signed-in user access to vendor 3297'
! grep -v '^#' "$repo/config/udev/50-zsa.rules" | grep -q '0666' || fail 'the ZSA rule makes the device writable by every account'

# Doctor fails while the rule is missing.
if run doctor/udev-rules.sh; then fail 'doctor passed with the rule missing'; fi
grep -q 'not installed' "$fixture/output" || fail 'doctor did not say the rule is missing'

# --check changes nothing; unattended without sudo it stops with exit 4.
run scripts/install-udev-rules.sh --check || fail '--check failed with sudo available'
[[ ! -e "$rules/$name" ]] || fail '--check installed the rule'
set +e; NO_SUDO=1 run scripts/install-udev-rules.sh --check; status=$?; set -e
[[ "$status" == 4 ]] || fail "--check without password-free sudo exited $status, not 4"

# Install: copied exactly, world-readable only, then udev is reloaded.
: > "$fixture/calls"
run scripts/install-udev-rules.sh || { cat "$fixture/output"; fail 'install failed'; }
cmp -s "$repo/config/udev/$name" "$rules/$name" || fail 'the rule was not installed exactly'
[[ "$(stat -c %a "$rules/$name")" == 644 ]] || fail 'the installed rule does not have mode 644'
grep -q 'udevadm control --reload-rules' "$fixture/calls" && grep -q 'udevadm trigger' "$fixture/calls" || fail 'udev was not reloaded after installing'
[[ "$(cat "$rules/70-other.rules")" == 'not ours' ]] || fail 'a rule this repository does not own was changed'
run doctor/udev-rules.sh || { cat "$fixture/output"; fail 'doctor failed after installing'; }

# A second run changes nothing and does not reload udev.
: > "$fixture/calls"
run scripts/install-udev-rules.sh
! grep -q 'reload-rules\|^sudo install' "$fixture/calls" || fail 'an up-to-date rule was installed or reloaded again'
grep -q 'up to date' "$fixture/output" || fail 'an up-to-date rule was not reported'

# A changed installed copy is drift, and the install replaces it.
printf '# edited by hand\n' >> "$rules/$name"
if run doctor/udev-rules.sh; then fail 'doctor passed with a hand-edited rule'; fi
grep -q 'differs' "$fixture/output" || fail 'doctor did not report the difference'
run scripts/install-udev-rules.sh
cmp -s "$repo/config/udev/$name" "$rules/$name" || fail 'the hand-edited rule was not replaced'

# An invalid rule in the repository is never installed.
printf 'BROKEN\n' >> "$repo/config/udev/$name"
before="$(cat "$rules/$name")"
if run scripts/install-udev-rules.sh; then fail 'an invalid rule was accepted'; fi
[[ "$(cat "$rules/$name")" == "$before" ]] || fail 'an invalid rule replaced the installed one'
if run doctor/udev-rules.sh; then fail 'doctor passed an invalid rule'; fi

# Unattended without password-free sudo: exit 4, nothing installed.
cp "$REPO_DIR/config/udev/$name" "$repo/config/udev/$name"
rm -f -- "$rules/$name"
set +e; NO_SUDO=1 DOTFILES_NONINTERACTIVE=1 run scripts/install-udev-rules.sh; status=$?; set -e
[[ "$status" == 4 && ! -e "$rules/$name" ]] || fail "unattended install without sudo exited $status or installed the rule"

printf '%s\n' 'PASS: device rules install only when valid and changed, reload udev, leave foreign rules alone, and are checked by doctor'
