#!/usr/bin/env bash
# Omarchy theme-set hook: pin a theme that `omarchy theme install` just cloned,
# and record a pinned theme chosen from Omarchy's menu as activated, so
# doctor does not report it as unverified.
# Linked to ~/.config/omarchy/hooks/theme-set.d/hyprdots-pin-theme by sync.sh.
# Pinning only acts on an unmanaged git clone; stock and hand-made themes are
# left alone. Opt out with HYPRDOTS_THEME_AUTOPIN=0 (hyprdots' own sync does,
# because it records its activations itself).

slug="${1:-}"
[[ -n "$slug" ]] || exit 0
[[ "${HYPRDOTS_THEME_AUTOPIN:-1}" != "0" ]] || exit 0

if [[ -z "${HYPR_DOTS_DIR:-}" && -f "$HOME/.dotfiles-env.sh" ]]; then
  # shellcheck disable=SC1091
  source "$HOME/.dotfiles-env.sh"
fi
[[ -n "${HYPR_DOTS_DIR:-}" && -x "$HYPR_DOTS_DIR/themes.sh" ]] || exit 0

lock="$HYPR_DOTS_DIR/config/themes.lock.tsv"
if grep -q "^$slug	" "$lock" 2>/dev/null; then
  python3 -B "$HYPR_DOTS_DIR/scripts/theme-activation.py" record "$slug" \
    --user-home "$HOME" --lock "$lock" >/dev/null 2>&1 || true
  exit 0
fi

path="$HOME/.config/omarchy/themes/$slug"
[[ -d "$path" && ! -L "$path" && -d "$path/.git" ]] || exit 0

notify() { command -v omarchy-notification-send >/dev/null && omarchy-notification-send "$@" || true; }

if output="$("$HYPR_DOTS_DIR/themes.sh" pin "$slug" 2>&1)"; then
  notify "Hyprdots pinned theme: $slug" "Commit config/themes.lock.tsv to keep it"
else
  notify "Hyprdots could not pin theme: $slug" "$output"
fi
exit 0
