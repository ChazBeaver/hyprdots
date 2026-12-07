# Task brief: converge the Linux monospace font to FiraCode

Agreed: 2026-12-06. Planning only; implementation, commits and pushes are separate.

## Outcome

On every Omarchy Linux build, the system monospace font is FiraCode Nerd Font
(slashed zero) after install and after every sync, without changing anything on
macOS. Today a fresh build keeps Omarchy's default JetBrains Mono (dotted zero)
everywhere except Ghostty, which names FiraCode directly.

## Inputs

- User report 2026-12-06: after a fresh Setupdots rebuild, zeros show a dot
  instead of FiraCode's slash. Diagnosis: `omarchy font current` and
  `fc-match monospace` returned JetBrains Mono; `~/.config/fontconfig/fonts.conf`
  did not exist; `ttf-firacode-nerd` was installed by appdots' `workstation`
  group. Nothing in any repository called `omarchy font set`.
- Requirement inherited from Setupdots' new-machine plan (§ "One font preference,
  native Omarchy application", criteria C4/C5): Hyprdots installs the Nerd Font
  and sync restores the chosen font from one intended-family declaration.
- Decisions recorded in [ADR-0002](../adr/0002-linux-monospace-font.md):
  monospace scope only; Hyprdots owns the Linux package; sync applies with
  `omarchy font set` on drift; the Alacritty `style`-key defect in Omarchy's
  setter is reported upstream, not worked around.
- Read-only references: `/usr/share/omarchy/bin/omarchy-font-set` (writes
  fontconfig, edits Alacritty/Kitty/Ghostty/foot with `sed --follow-symlinks -i`,
  restarts the shell, honours `OMARCHY_FONT_HEADLESS=1`) and
  `/usr/share/omarchy/install/omarchy-base.packages` (ships
  `ttf-jetbrains-mono-nerd-basic`, not FiraCode).

## Scope and authorization

Hyprdots:

- `config/font.txt`: one line, `FiraCode Nerd Font`. Reject an empty value,
  more than one non-comment line, or control characters.
- A required Linux package list, for example `packages/linux/required.txt`,
  holding `ttf-firacode-nerd`. `packages/linux/install.sh` installs it on every
  profile (including `core`) before the optional `apps` check; `--check` and
  unattended `sudo -n` behaviour match the existing package path. This is part
  of the always-installed desktop, not a new selectable group.
- `lib/font.sh` with a sync step "Converging monospace font" in `sync.sh`,
  reported through `failed_steps` like themes and plugins:
  1. If the family is absent from `fc-list`, fail the step with the repair
     command (`./install.sh`); sync never installs packages.
  2. If `omarchy font current` equals the desired family, do nothing.
  3. Otherwise run `omarchy font set "<family>"`, with
     `OMARCHY_FONT_HEADLESS=1` when `HYPRDOTS_OFFLINE=1` or no Hyprland session.
  4. Re-read `omarchy font current` and `fc-match -f '%{family[0]}' monospace`.
  5. Resolve the Ghostty config's real path; if it is inside a Git checkout,
     require that file to have no uncommitted change after the step (a change
     present before the step that the setter removed is fine). Otherwise fail
     the step and name the file. Do not revert files.
- `doctor/font.sh` (read-only): required package installed; `font.txt` valid;
  `omarchy font current` and fontconfig monospace equal the desired family;
  Ghostty's effective `font-family` equals it.
- `doctor/packages.sh`: always check required packages; keep the Omarchy-base
  and appdots overlap checks covering them.
- `tests/font.sh` and updates to `tests/sync.sh` as needed; README, MANUAL,
  INSTALL (replace "Planned font convergence is separate follow-up work") and
  GLOSSARY.
- `AGENTS.md` Boundaries currently says personal packages go only in
  `pacman.txt`/`aur.txt` (the `apps` group). Add the required list there,
  limited to packages the always-installed desktop needs.

Appdots (one row; macOS behaviour unchanged):

- `packages/names.tsv`: change the `ttf-firacode-nerd` platform from `all` to
  `macos`. Brew cask `font-fira-code-nerd-font` stays. Leave the `workstation`
  group and the shared Ghostty config untouched.

Setupdots: mark open decision 1 (font scope) resolved and point to this brief.
No coordinator change: the `omarchy-full` build already runs Hyprdots.

Out of scope: proportional UI and website fonts, Omarchy Shell font sizes in
`shell.toml`, Alacritty/Kitty/foot config ownership, any workaround for the
Alacritty `style` defect, edits under `/usr/share/omarchy/`, macOS fonts.

Accepted consequences: a font picked through Omarchy's menu is reverted to the
declared family at the next sync. Plain Arch without Omarchy, using appdots
alone, no longer installs FiraCode automatically.

## Acceptance criteria

- C1: On Omarchy Linux, `./install.sh` with any profile (`core` or `full`)
  installs `ttf-firacode-nerd`; unattended mode never prompts.
- C2: After sync, `omarchy font current` and `fc-match monospace` report
  FiraCode Nerd Font, and Ghostty, Alacritty, Kitty and foot name it.
- C3: Sync on a machine already at the desired family calls no setter, restarts
  nothing, and changes no file.
- C4: With the font package missing, sync reports the font step incomplete with
  the `./install.sh` repair, still runs its other steps, and exits non-zero.
- C5: After sync, every Git checkout reachable through the Ghostty config path
  (appdots) has no new uncommitted change; a change that would remain fails
  the step and names the file.
- C6: `./doctor.sh` fails with a specific message for each of: package missing,
  invalid `font.txt`, fontconfig drift, Ghostty family drift; passes otherwise.
- C7: macOS is unaffected: appdots on macOS still plans and installs
  `cask:font-fira-code-nerd-font`; the shared Ghostty config is unchanged; no
  Hyprdots code runs on macOS.
- C8: On Linux, `appdots/install.sh --list` no longer lists `ttf-firacode-nerd`,
  and Hyprdots' ownership-overlap check passes.

## Verification

| Criterion | Isolated tests | Machine diagnostics | Live activation |
| --- | --- | --- | --- |
| C1 | Package fixtures for `core`/`full`, `--check`, unattended `sudo -n` | `doctor/packages.sh` | Fresh Omarchy VM install |
| C2 | Stubbed `omarchy`/`fc-match` fixture: drift triggers one setter call | `doctor/font.sh` | Terminal and launcher show a slashed zero |
| C3 | Fixture: matching font → setter not called, no file mtimes change | Second `./sync.sh` | No shell restart observed |
| C4 | Fixture without the family in stub `fc-list` | `./doctor.sh` names the package | — |
| C5 | Fixture Git checkout behind a symlinked Ghostty dir; stub setter that dirties it | `git -C "$APP_DOTS_DIR" status --short` before/after | Change font via Omarchy menu, then sync |
| C6 | One doctor fixture per drift kind | `./doctor.sh` | — |
| C7 | Appdots `tests/packages.sh`/`groups.sh` case for macOS planning of the row | Appdots `./test.sh` | `macos-full` build (when available) |
| C8 | Appdots Linux planning case | Hyprdots `doctor/packages.sh` | — |

Run `./test.sh` and `./doctor.sh` in both Hyprdots and Appdots. Never run an
install to test; package installation is verified on a fresh VM.

## Open questions

None blocking. Separately offered: an upstream Omarchy report for the setter's
Alacritty `style`-key removal.

## Completion evidence

| Criterion | Verdict | Evidence |
| --- | --- | --- |
| C1 | NOT VERIFIED | |
| C2 | NOT VERIFIED | Interim only: on 2026-12-06 `omarchy font set` was run by hand on the rebuilt machine; `omarchy font current` and `fc-match monospace` then reported FiraCode. |
| C3 | NOT VERIFIED | |
| C4 | NOT VERIFIED | |
| C5 | NOT VERIFIED | Interim only: appdots `git status --short` was clean after the manual setter run. |
| C6 | NOT VERIFIED | |
| C7 | NOT VERIFIED | |
| C8 | NOT VERIFIED | |
