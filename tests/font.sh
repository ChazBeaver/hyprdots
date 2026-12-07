#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'
# Monospace font convergence (ADR-0002): lib/font.sh's sync step and
# doctor/font.sh, with omarchy, fontconfig, and Hyprland stubbed.

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." &>/dev/null && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

mkdir -p "$fixture/bin" "$fixture/home"
export FONT_TEST_STATE="$fixture/current" FONT_TEST_LOG="$fixture/calls"
cat > "$fixture/bin/omarchy" <<'STUB'
#!/usr/bin/env bash
[[ "$1" == font ]] || exit 99
case "$2" in
  current) cat "$FONT_TEST_STATE" 2>/dev/null ;;
  set)
    printf 'set %s headless=%s\n' "$3" "${OMARCHY_FONT_HEADLESS:-}" >> "$FONT_TEST_LOG"
    [[ "${SETTER_FAILS:-0}" != 1 ]] || exit 1
    [[ "${SETTER_IGNORED:-0}" == 1 ]] || printf '%s\n' "$3" > "$FONT_TEST_STATE"
    config="$HOME/.config/ghostty/config"
    if [[ -f "$config" ]]; then
      if [[ "${SETTER_DIRTIES:-0}" == 1 ]]; then
        printf '# stray\n' >> "$config"
      else
        sed --follow-symlinks -i "s/font-family = \".*\"/font-family = \"$3\"/" "$config"
      fi
    fi ;;
  *) exit 99 ;;
esac
STUB
cat > "$fixture/bin/fc-list" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' 'JetBrainsMono Nerd Font' ${FONT_PRESENT:+'FiraCode Nerd Font,FiraCode Nerd Font Med'}
STUB
printf '%s\n' '#!/usr/bin/env bash' 'exit 1' > "$fixture/bin/hyprctl"
chmod +x "$fixture"/bin/*
export PATH="$fixture/bin:$PATH" HOME="$fixture/home"
export FONT_FILE="$fixture/font.txt"
printf '# comment\n\nFiraCode Nerd Font\n' > "$FONT_FILE"

run_sync_font() {
  : > "$FONT_TEST_LOG"
  REPO_DIR="$REPO_DIR" bash -c '
    set -euo pipefail
    IFS=$'"'"'\n\t'"'"'
    source "$REPO_DIR/lib/log.sh"
    source "$REPO_DIR/lib/font.sh"
    sync_font
  ' > "$fixture/out" 2>&1
}
run_doctor() { bash "$REPO_DIR/doctor/font.sh" > "$fixture/out" 2>&1; }

# Appdots-like checkout that the Ghostty directory links into.
checkout="$fixture/appdots"
mkdir -p "$checkout/ghostty"
printf 'font-family = "FiraCode Nerd Font"\nfont-size = 12\n' > "$checkout/ghostty/config"
git -C "$checkout" init -q -b main
git -C "$checkout" add .
git -C "$checkout" -c user.name=Test -c user.email=test@example.invalid commit -qm initial
mkdir -p "$HOME/.config"
ln -s "$checkout/ghostty" "$HOME/.config/ghostty"

# C4: package missing -> step fails with the repair, setter never runs.
printf 'JetBrainsMono Nerd Font\n' > "$FONT_TEST_STATE"
! run_sync_font || fail 'sync passed without the font installed'
grep -q 'Run ./install.sh' "$fixture/out" || fail 'missing font did not name ./install.sh'
[[ ! -s "$FONT_TEST_LOG" ]] || fail 'setter ran without the font installed'
! run_doctor || fail 'doctor passed without the font installed'

export FONT_PRESENT=1

# C2: drift -> one setter call, headless without Hyprland, font converged,
# tracked Ghostty file unchanged.
run_sync_font || { cat "$fixture/out" >&2; fail 'sync failed on drift'; }
[[ "$(grep -c '^set ' "$FONT_TEST_LOG")" == 1 ]] || fail 'setter not called exactly once'
grep -q '^set FiraCode Nerd Font headless=1$' "$FONT_TEST_LOG" || fail 'setter not headless without a session'
[[ "$(cat "$FONT_TEST_STATE")" == 'FiraCode Nerd Font' ]] || fail 'font did not converge'
[[ -z "$(git -C "$checkout" status --porcelain)" ]] || fail 'tracked Ghostty config changed'
run_doctor || { cat "$fixture/out" >&2; fail 'doctor failed after convergence'; }

# C3: already converged -> no setter call, no file change.
before="$(stat -c %Y "$checkout/ghostty/config")"
run_sync_font || fail 'sync failed when already converged'
[[ ! -s "$FONT_TEST_LOG" ]] || fail 'setter ran with no drift'
[[ "$(stat -c %Y "$checkout/ghostty/config")" == "$before" ]] || fail 'converged sync touched Ghostty'

# A menu change that dirtied the checkout is repaired by the setter.
printf 'JetBrainsMono Nerd Font\n' > "$FONT_TEST_STATE"
sed -i 's/FiraCode Nerd Font/JetBrainsMono Nerd Font/' "$checkout/ghostty/config"
! run_doctor || fail 'doctor missed fontconfig and Ghostty drift'
grep -q 'Ghostty font-family is JetBrainsMono Nerd Font' "$fixture/out" || fail 'doctor did not name Ghostty drift'
run_sync_font || { cat "$fixture/out" >&2; fail 'sync did not repair an Omarchy menu change'; }
[[ -z "$(git -C "$checkout" status --porcelain)" ]] || fail 'repair left the checkout dirty'

# C5: a setter that leaves the tracked file changed fails and names it.
printf 'JetBrainsMono Nerd Font\n' > "$FONT_TEST_STATE"
! SETTER_DIRTIES=1 run_sync_font || fail 'sync hid a tracked Ghostty change'
grep -q 'changed a tracked Ghostty config' "$fixture/out" || fail 'tracked change not reported'
git -C "$checkout" checkout -q -- ghostty/config

# Setter failure and a setter that does not take effect both fail the step.
printf 'JetBrainsMono Nerd Font\n' > "$FONT_TEST_STATE"
! SETTER_FAILS=1 run_sync_font || fail 'setter failure was hidden'
! SETTER_IGNORED=1 run_sync_font || fail 'ineffective setter was hidden'
grep -q 'still JetBrainsMono Nerd Font' "$fixture/out" || fail 'unconverged font not reported'

# C6: invalid declarations fail sync and doctor before anything runs.
printf 'FiraCode Nerd Font\n' > "$FONT_TEST_STATE"
for bad in '' 'FiraCode Nerd Font\nJetBrainsMono Nerd Font\n' $'Fira\tCode\n'; do
  printf "$bad" > "$FONT_FILE"
  ! run_sync_font || fail "sync accepted an invalid font.txt"
  [[ ! -s "$FONT_TEST_LOG" ]] || fail 'setter ran with an invalid font.txt'
  ! run_doctor || fail 'doctor accepted an invalid font.txt'
done
rm "$FONT_FILE"
! run_doctor || fail 'doctor accepted a missing font.txt'

# The shipped declaration names one family and its package is required.
FONT_FILE="$REPO_DIR/config/font.txt" REPO_DIR="$REPO_DIR" bash -c '
  source "$REPO_DIR/lib/log.sh"; source "$REPO_DIR/lib/font.sh"
  [[ "$(font_desired)" == "FiraCode Nerd Font" ]]' || fail 'unexpected shipped font.txt'
grep -qx 'ttf-firacode-nerd' "$REPO_DIR/packages/linux/required.txt" || fail 'font package is not required'

printf 'PASS: font sync converges only on drift, keeps tracked Ghostty clean, reports missing packages and bad declarations; doctor names drift\n'
