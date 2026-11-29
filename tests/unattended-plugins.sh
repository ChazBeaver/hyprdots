#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
mkdir "$fixture/bin"
export PLUGIN_INSTALL_TRACE="$fixture/trace"
printf '%s\n' '#!/usr/bin/env bash' 'exit 1' > "$fixture/bin/pacman"
printf '%s\n' '#!/usr/bin/env bash' 'exit 99' > "$fixture/bin/omarchy"
printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$fixture/bin/ai-usagebar"
printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$fixture/bin/herdr"
cat > "$fixture/bin/yay" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$PLUGIN_INSTALL_TRACE"
[[ " $* " == *' --sudoflags=-n '* && " $* " == *' --nosudoloop '* && " $* " == *' --noconfirm '* ]] || exit 99
exit "${PLUGIN_INSTALL_EXIT:-0}"
STUB
cat > "$fixture/bin/sudo" <<'STUB'
#!/usr/bin/env bash
[[ "$1" == -n ]] || exit 99
exit "${PLUGIN_INSTALL_EXIT:-0}"
STUB
chmod +x "$fixture"/bin/*
export PATH="$fixture/bin:$PATH" DOTFILES_NONINTERACTIVE=1
"$repo/scripts/setup-plugins.sh" --yes > "$fixture/success.out"
grep -q -- 'ai-usagebar-bin' "$PLUGIN_INSTALL_TRACE"
status=0
PLUGIN_INSTALL_EXIT=42 "$repo/scripts/setup-plugins.sh" --yes > "$fixture/failure.out" 2>&1 || status=$?
[[ "$status" == 42 ]] || { cat "$fixture/failure.out"; exit 1; }
# Reject macOS before looking at Omarchy paths, package tools, or the desktop.
printf '%s\n' '#!/usr/bin/env bash' 'printf "Darwin\n"' > "$fixture/bin/uname"
chmod +x "$fixture/bin/uname"
status=0
"$repo/install.sh" --check > "$fixture/platform.out" 2>&1 || status=$?
[[ "$status" == 4 ]]
printf '%s\n' 'PASS: unattended plugin packages, failures, and Linux-only entrypoint'
