# Manual operations

Examples start in `~/Projects/home/hyprdots` on an installed Omarchy Quattro
system. Requirements include Bash, Git, jq, Python 3 (plugin checks), and
the Omarchy/Arch tools. Use a terminal in the desktop session for live shell
and Hyprland checks. Replace `nvim` with another editor if needed.

To install, run `./install.sh full` or `./install.sh core` (`./install.sh list`
shows the menu); see [INSTALL.md](INSTALL.md). For an unattended run, use
`./install.sh check` and then add `--non-interactive`.

## Install and update

For the first installation after cloning:

```bash
cd ~/Projects/home/hyprdots
./install.sh full
source ~/.dotfiles-env.sh
```

The installer backs up conflicts, installs packages, syncs configuration and
pinned sources, offers plugin dependency installation, and runs doctor.
It requires network/package privileges and returns nonzero if setup remains
incomplete. For an existing installation:

```bash
cd ~/Projects/home/hyprdots
git status --short
git pull --ff-only
./sync.sh
./doctor.sh
```

Sync updates the environment file, installs links, restores exact theme and
plugin pins, and reloads the running shell/Hyprland. It may clone/fetch missing
pins, but installs no packages and does not select a different active theme.
It refreshes the current managed theme when stale and rebuilds theme previews.
The selected wallpaper is retained if it still exists after activation.
It refuses dirty managed community checkouts; inspect and preserve their
changes before retrying. A theme link left by an earlier pin of the same slug,
or a dangling one, is saved under theme backups and relinked; a link pointing
outside the managed theme sources is refused until moved aside, after the
other themes are linked. Links, themes and plugins converge independently: a
refused manifest path (a real file or foreign link) is reported, the remaining
steps still run, and sync ends with `Hyprdots sync incomplete` and a nonzero
status. Doctor names the blocking path; move it aside with `bash scripts/backup.sh`.
Only an unsafe managed parent directory stops sync before themes and plugins.
To sync using only locally available commits:

```bash
HYPRDOTS_OFFLINE=1 ./sync.sh
```

Offline mode still changes files/links and skips live service reloads. It
fails for missing sources/commits; it is not a dry run. After returning to
the desktop, run normal sync and doctor. `scripts/backup.sh`, `sync.sh`, and `doctor.sh` take no options; appending
`--help` does not make them read-only. `./install.sh` with no arguments prints
help. `themes.sh` and `scripts/setup-plugins.sh` do have help modes.

## Diagnostics and tests

Each check can be run from the repo root:

| Example | Purpose |
| --- | --- |
| `./doctor.sh` | Run all checks; success ends with `All checks passed.` |
| `bash doctor/font.sh` | Check that the declared monospace font is installed and selected, including Ghostty's family. |
| `bash doctor/hyprland.sh` | Inspect live Hyprland configuration errors. |
| `bash doctor/packages.sh` | Check required and personal packages and ownership overlap. |
| `bash doctor/plugin-readiness.sh` | Check enabled plugin runtime requirements. |
| `bash doctor/plugins.sh` | Validate pins, plugin manifests, bar configuration, and baselines. |
| `bash doctor/shell-settings.sh` | Check that Omarchy's `shell.json` holds every setting the hyprdots copy declares; names `./sync.sh` or `./sync.sh --keep-shell` as the fix. |
| `bash doctor/symlinks.sh` | Validate manifest-owned links and retired paths; names real files or foreign links that sync refuses to replace. |
| `bash doctor/themes.sh` | Check theme pins, sources, links, active-theme freshness, and previews. |
| `bash doctor/system-sleep.sh` | Check that each hook in `config/system-sleep/` is installed in `/usr/lib/systemd/system-sleep/` exactly as shipped and executable. |
| `bash doctor/voxtype.sh` | Check the selected backend, local models, managed settings and restricted user service when `apps` is selected. |
| `bash doctor/udev-rules.sh` | Check that each device rule in `config/udev/` is installed in `/etc/udev/rules.d/` exactly as shipped and passes `udevadm verify`. |
| `bash scripts/misc/check-drift.sh` | Wrapper that runs the same aggregate doctor and returns its status. |

Warnings can accompany a passing doctor; errors return nonzero. A socket
connection error requires rerunning in a session that can reach the desktop,
not assuming the configuration is invalid.

Run every self-contained suite through the repository entrypoint:

```bash
./test.sh
```

The runner discovers `tests/*.sh`, runs each script separately, continues
after failures, and returns nonzero if any suite fails. The suites cover
root sync with a blocked path, the symlink doctor, theme reconciliation and
activation, the theme CLI and removal integration, plugin package
requirements, required and optional packages, font convergence, stock-theme
retirement, device rules, clock formats, the Stay Awake indicator and shortcut,
the Herdr SSH switch and its reminders, and weather behavior. They use
temporary fixtures and no network. To investigate one area, run that script
directly, for example `bash tests/themes-cli.sh`.
Files under `lib/` are sourced internal helpers, not standalone commands.

## Backup, recovery, and desktop edits

```bash
cd ~/Projects/home/hyprdots
bash scripts/backup.sh
./sync.sh
./doctor.sh
```

Backup moves conflicting real manifest targets to adjacent
`.hyprdots-backup.<timestamp>` paths. Theme reconciliation separately saves
unmanaged conflicts under `~/.local/state/hyprdots/backups/`. Inspect backups:

```bash
find ~/.config -name '*.hyprdots-backup.*' -print
find ~/.local/state/hyprdots/backups -mindepth 1 -maxdepth 4 -print
```

The second command reports a missing directory if no theme backup exists.
To recover a specific file, inspect its saved copy before replacing the link;
for example, after setting `saved` to an existing backup:

```bash
saved="$HOME/.config/hypr/bindings.lua.hyprdots-backup.REPLACE_WITH_TIMESTAMP"
test -f "$saved" && test -L ~/.config/hypr/bindings.lua &&
  unlink ~/.config/hypr/bindings.lua && cp -a "$saved" ~/.config/hypr/bindings.lua
hyprctl reload
hyprctl configerrors
```

That deliberately creates drift; sync manages the path again. To keep an
edit permanently, edit the source in the repo instead:

```bash
nvim active/omarchy/.config/hypr/bindings.lua
hyprctl reload
hyprctl configerrors         # expected: no error text
./doctor.sh
```

For bar, idle, dock, or plugin settings, either edit the hyprdots copy and
apply it:

```bash
nvim active/omarchy/.config/omarchy/shell.json
jq empty active/omarchy/.config/omarchy/shell.json
./sync.sh
./doctor.sh
```

or change them from Omarchy's menu, then keep the on-screen values:

```bash
./sync.sh --keep-shell
git diff -- active/omarchy/.config/omarchy/shell.json
./doctor.sh
```

`--keep-shell` copies only settings the hyprdots copy already declares; add a
new key to the copy first to start keeping it.

Add new owned paths to `config/links.tsv`, then backup/sync/check. Never edit
packaged files under `/usr/share/omarchy/`. `hypr-opacity-cycle` (or
`bash bin/linux/hypr-opacity-cycle.sh`) cycles transparent → blur → opaque,
writes the selected state and reloads Hyprland; `SUPER+BACKSPACE` invokes it.
Run `hyprctl configerrors` afterward when diagnosing it.

## Voxtype

The optional third column in `config/links.tsv` limits the shortcut file,
playback hook and systemd drop-in to the `apps` selection. The installer
prepares the local configuration before calling `omarchy install dictation
voxtype`. Only the installer selects the backend and fetches missing models.

`./sync.sh` merges `config/voxtype/settings.toml` into the regular
`~/.config/voxtype/config.toml` file. It preserves unrelated settings,
comments, hints and learned replacements. Keep vocabulary and corrections
in the local file. New installs start without personal hints or rules.
The repository ignores copied Voxtype data directories and accepts only
the shared policy files under `config/voxtype/`. If a custom pre-recording
command blocks sync, review and move it aside first. Retry after dictation
finishes if the service is busy.

Run `bash tests/voxtype.sh` for isolated selection, configuration and music
tests. For a live check, use `voxtype status` and `voxtype info accel`. Play
music, dictate a sentence with Right Alt and check that stereo resumes
after the text appears. Try again with music already paused. It should stay
paused. The optional vocabulary and evaluation tools live in agentdots.

## Device rules

```bash
cd ~/Projects/home/hyprdots
nvim config/udev/50-zsa.rules   # one rule file per device family
udevadm verify config/udev/50-zsa.rules
bash doctor/udev-rules.sh
./install.sh reinstall          # installs changed rules and reloads udev
```

Rule files are named `NN-name.rules` and must sort before
`73-seat-late.rules`, which applies `TAG+="uaccess"`. The install step copies
only files from `config/udev/`, never touches other files in
`/etc/udev/rules.d/`, and refuses a rule that `udevadm verify` rejects. An
unattended run checks during preflight that it may install them with
`sudo -n` and stops with exit 4 otherwise.

## Sleep hooks

```bash
cd ~/Projects/home/hyprdots
nvim config/system-sleep/hyprdots-audio-resume   # one executable per concern
bash tests/system-sleep.sh
bash doctor/system-sleep.sh
./install.sh reinstall          # installs changed hooks
```

systemd-sleep runs each hook with `pre` or `post` and the sleep type. Hooks
are named `hyprdots-*`, must be executable, and must parse as Bash; the
install step writes only those names and never touches other hooks in
`/usr/lib/systemd/system-sleep/`. `user.slice` stays frozen until every
hook returns, so a hook that acts on user services schedules the work with
`systemd-run --no-block` instead of waiting for it. An unattended run checks
during preflight that it may install them with `sudo -n`.

## Packages and plugin setup

```bash
cd ~/Projects/home/hyprdots
nvim packages/linux/pacman.txt   # repo packages, one name per line
nvim packages/linux/aur.txt      # AUR packages, one name per line
bash packages/linux/install.sh
bash doctor/packages.sh
```

These two files are the optional `apps` group. On a machine installed with
the `core` profile the installer skips them and `doctor/packages.sh` skips
their installed-package check. `packages/linux/required.txt` is not a group:
every profile installs any of its packages that are missing, and the doctor
always checks them.
Cross-platform command-line tools belong in appdots' `packages/groups.txt`.

`bash packages/linux/core.sh` is a compatibility wrapper for the same
installer; it is not a declarations-only file. Both install packages through
Omarchy and require network/package privileges. Removing a name from a
manifest does not uninstall it; use `omarchy pkg --help` for the installed
package-management commands after checking whether another repo needs it.

Plugin dependencies are separate from personal packages:

```bash
bash scripts/setup-plugins.sh --help
bash scripts/setup-plugins.sh --no      # print missing packages/manual steps; install nothing
bash scripts/setup-plugins.sh           # offer package installation in an interactive terminal
bash scripts/setup-plugins.sh --yes     # accept package installation without the prompt
bash doctor/plugin-readiness.sh
```

Choose one setup mode. `--no` returns 2 when required setup is incomplete;
`--yes` does not perform authentication, daemon builds, user-unit creation,
or enrollment. It prints those manual steps for enabled plugins. For example,
the calendar's optional onboarding uses
`~/.config/omarchy/plugins/tmn73.calendar/sync/setup` after enabling that
plugin. Read its installed README before running the printed command.

## Themes

Inspect the state before choosing an operation:

```bash
cd ~/Projects/home/hyprdots
./themes.sh --help
./themes.sh status
omarchy theme list
omarchy theme current
```

To restore committed theme pins and refresh the desktop without syncing other
configuration, run `./themes.sh sync`. Root `./sync.sh` uses the same workflow.
It updates all declared themes and their previews, then reapplies the current
managed theme when its active copy needs a refresh. Each machine keeps its
theme selection. A valid selected wallpaper, including an external image, is
preserved; a removed image falls back to the updated theme's first wallpaper.
Stock and unmanaged active themes keep their configuration.

Successful activation is recorded locally under
`~/.local/state/hyprdots/themes/`. These receipts are machine state, never Git
content. They let sync repair a stale active copy even if the source update
happened earlier, and let subsequent unchanged syncs skip activation. The first
sync, a missing receipt, or a newly selected managed theme without matching
evidence can cause one refresh to establish a baseline. Doctor verifies source
and active-file fingerprints; it does not inspect every application's live UI.

Offline mode and an unavailable desktop defer visual work. Run normal sync
from the desktop session to finish it. Installation, activation, and preview
errors return nonzero; a later sync retries unfinished work. Doctor reports
stale or unverified activation/previews with that recovery command. A successful
offline installation alone does not certify the displayed theme as current.

To install a community theme, run `omarchy theme install` and enter its
reviewed Git URL in the prompt. This downloads and selects the theme; an
existing theme with the same slug is replaced. The installed theme-set hook
normally pins the clone automatically. For an already installed unpinned
clone, substitute its slug from `status`:

```bash
./themes.sh pin coffee       # only if coffee is installed as a real Git clone
./themes.sh pin --all        # alternative: all installed unpinned clones
git diff -- config/themes.lock.tsv
./themes.sh sync
bash doctor/themes.sh
```

Whole-repository community themes must stay real clones, not symlinks.
`pin`, `unpin`, `update`, and `draft` accept multiple slugs. Stock themes
are not pinned. To upgrade an existing pin (network required):

```bash
./themes.sh update coastal-village
# Alternative: update every source deliberately.
./themes.sh update --all
```

Run only the desired update. It advances pins and checks out new commits
immediately. Review the source diff command printed by the script and
`git diff -- config/themes.lock.tsv`, then run `./themes.sh sync` and doctor. Updating one vault
theme advances **every pin sharing that vault source**. Sync alone restores
the old pin and cannot adopt newer vault commits.

To refresh the current theme after an update, run `./themes.sh sync`.
To choose a different theme or cycle its wallpapers explicitly:

```bash
omarchy theme set coastal-village
omarchy theme bg next
```

To stop persisting a theme while keeping an installed copy:

```bash
./themes.sh unpin coastal-village
./themes.sh status
```

For a clone, selecting it again normally auto-pins it. Suppress that hook for
one selection with `HYPRDOTS_THEME_AUTOPIN=0 omarchy theme set coffee`.
To remove a theme completely, unpin it first, select another theme, then run
`omarchy theme remove coastal-village`. Removing without unpinning makes sync
restore it. Review the lock diff and doctor before committing the decision.

The hook `bin/linux/hyprdots-theme-hook.sh` is normally called by Omarchy,
with a slug argument. Manual equivalent (for an installed unmanaged clone):

```bash
HYPR_DOTS_DIR="$PWD" bash bin/linux/hyprdots-theme-hook.sh coffee
```

It notifies on failure and exits 0, so verify the result with `themes.sh
status`. `HYPRDOTS_THEME_AUTOPIN=0` makes the hook a no-op.

To persist a new hand-made theme, follow the [vault walkthrough](../omarchy-theme-vault/README.md#new-hand-made-theme).
`./themes.sh draft my-dusk` copies its palette/icons/backgrounds into the
theme vault, **commits and pushes the vault**, and updates the lock. It
requires a clean vault checkout, push access, an existing `personal-drafts`
lock entry, and an unmanaged theme directory. It is not a local preview.
Other theme files/scripts are not copied by `draft`; preserve them deliberately
in the vault if the theme needs them. Override the working vault path with
`HYPRDOTS_THEME_DRAFTS_DIR=/path/to/omarchy-theme-vault ./themes.sh draft my-dusk`.

After publishing a vault directory rename, adopt it with
`./themes.sh rename old-slug new-slug`. The full edit, publish, rename,
verify, and lock-commit sequence is in the
[vault README](../omarchy-theme-vault/README.md#rename-a-theme).

To maintain an installed community theme yourself, prepare and review its copy
at `themes/<slug>` in the working vault, retain attribution, and publish it.
Then run `./themes.sh adopt <slug> [commit]`. Omit the commit to use the vault
source's latest published revision. The command requires a clean community
checkout at its pin and a clean installed vault source. It validates the
adopted theme and every sibling before changing the lock, updates all vault
pins together, and backs up the original clone before linking the vault copy.
Review the vault contents first: Omarchy treats the adopted copy as your own
configuration. Archive upstream Lua/terminal/extension configs that should
remain inactive. Adoption does not publish the vault or select the theme.
Run `./themes.sh sync` and doctor, select the theme if desired, and commit the
resulting lock change.

### Replace a packaged theme entirely

Stock Ethereal was explicitly retired in favor of the pinned personal
`ethereal` theme. After restoring its personal pin, converge that decision:

```bash
./sync.sh
./themes.sh retire-stock
./themes.sh sync
./doctor.sh
omarchy theme switcher --preload
```

`retire-stock` reads `config/retired-stock-themes.txt`. It refuses to remove a
stock theme unless a same-name personal vault theme is pinned and linked.
When needed, it authenticates with sudo in a terminal or pkexec otherwise,
adds an include in pacman's `[options]`, writes the narrow `NoExtract` rules,
and removes the named stock directories. Other pacman settings are preserved;
changed configuration files receive adjacent `.hyprdots-backup.*` copies.
The exclusion prevents future package upgrades from restoring the stock theme.

To undo a retirement, remove its slug from the manifest and run
`./themes.sh retire-stock` again. This updates the exclusion but does not
reinstall files; a later explicit Omarchy package reinstall or upgrade restores
them. The package database still records which package supplies those files.
Use `bash tests/stock-theme-retirement.sh` for isolated removal, package-config,
path validation, and idempotence checks; it does not need root or network access.

## Plugins

To enable a plugin already pinned and installed, use the Omarchy CLI; for
example, the optional calendar:

```bash
omarchy plugin enable tmn73.calendar --section right
bash scripts/setup-plugins.sh --no
./sync.sh --keep-shell
git diff -- active/omarchy/.config/omarchy/shell.json
./doctor.sh
```

The shell writes enabled state/settings to Omarchy's own config;
`--keep-shell` copies them into the repo. Check the repo diff and keep only
intentional non-secret settings. To disable it again, run
`omarchy plugin disable tmn73.calendar` and `./sync.sh --keep-shell`, inspect
the diff, and run doctor.
Disabling does not remove its installation pin.

For a deliberate upgrade, fetch without moving the installed checkout:

```bash
plugin_dir="$HOME/.config/omarchy/plugins/tmn73.calendar"
git -C "$plugin_dir" status --short
git -C "$plugin_dir" fetch origin
git -C "$plugin_dir" remote show origin  # identify its default branch
git -C "$plugin_dir" log --oneline --all -10
```

Choose a revision from that output; replace `REVIEWED_REVISION` below with
its hash or remote ref. Resolve the full 40-character hash and review the diff:

```bash
plugin_revision=$(git -C "$plugin_dir" rev-parse 'REVIEWED_REVISION^{commit}')
git -C "$plugin_dir" diff HEAD "$plugin_revision"
printf '%s\n' "$plugin_revision"
nvim config/plugins.lock.tsv
./sync.sh
bash scripts/setup-plugins.sh --no
./doctor.sh
```

In the editor, replace only that plugin row's third (commit) field with the
reviewed full hash. The file uses literal tabs. To add a new plugin, first
review its Git source and root `manifest.json`; add a row containing its
manifest ID, credential-free canonical HTTPS GitHub `.git` URL, and reviewed
full hash. Run sync, then `omarchy plugin enable PLUGIN_ID` (replace the ID).
Add runtime requirements to `config/plugin-requirements.json` following an
existing entry before running setup/doctor. Keep package needs there rather
than duplicating them in personal package lists.

To retire a pin, disable the plugin first, remove its row and any unused
requirements entry, and run doctor. Sync leaves the existing checkout as an
unmanaged experiment; use `omarchy plugin --help` for explicit removal.

Personal plugins live under `active/omarchy/.config/omarchy/plugins/` and
reload on save. After an Omarchy/backend upgrade, compare each plugin with
its source recorded in `UPSTREAM`, port intended changes, test the UI, and
update that record. For example:

```bash
cat active/omarchy/.config/omarchy/plugins/chaz.lock/UPSTREAM
diff -ru /usr/share/omarchy/shell/plugins/lock active/omarchy/.config/omarchy/plugins/chaz.lock
omarchy-shell shell rescanPlugins
./doctor.sh
```

`diff` exits 1 for expected personal differences. For `chaz.clock`, run
`bash tests/clock.sh` to check the installed clock's format cycle and the
hyprdots Clock menu together. Use `omarchy bar get chaz.clock format` to
read the current selection. As with other [bar settings](README.md#omarchy-shell-settings),
`./sync.sh` restores the saved choice.

For `chaz-weather`, compare
the Omarchy weather implementation for integration changes and run
`bash tests/weather.sh` to check the retained Meteobar 0.5.4 presentation/data
contract. Weather uses Quickshell and `curl` directly; there is no Meteobar
executable to install or upgrade. Keep its cache and location out of Git.
