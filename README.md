# Hyprdots

Hyprdots is the small personal layer applied after a fresh Omarchy Quattro
installation. It persists intentional Hyprland behavior, a custom Quattro lock
and idle experience, and a curated list of non-default packages without taking
ownership of application configs managed by
[appdots](../appdots/README.md).

See the [manual operations guide](MANUAL.md) for complete examples of every
script, theme lifecycle, plugin/package maintenance, recovery, and tests.

[INSTALL.md](INSTALL.md) is the full installer reference, including the unattended `--non-interactive` form.
The contract documents prerequisite checks, private logs, failures, and recovery.

## Fresh Omarchy Quattro build

Personal repositories live under `~/Projects/home/<repo>` on every machine.
Create that parent before cloning, then install this checkout:

```bash
mkdir -p ~/Projects/home
git clone <repo-url> ~/Projects/home/hyprdots
cd ~/Projects/home/hyprdots
./install.sh full
```

There are four commands: `./install.sh` (install or change what is installed),
`./sync.sh` (re-apply after a `git pull` or an edit), `./doctor.sh` (read-only
health check), and `./themes.sh` (theme pins). `./install.sh list` shows the
profiles.

`./install.sh` is the convergence command for a new machine. It verifies Quattro, backs up
conflicting paths owned by this repository, installs declared packages, links
configuration, offers to install safe dependencies for enabled plugins,
reloads active services when possible, and runs diagnostics.

After pulling future changes, apply them without sudo or package work:

```bash
./sync.sh
```

Run read-only diagnostics at any time with:

```bash
./doctor.sh
```

## Environment

`./install.sh` creates or repairs `HYPR_DOTS_DIR` and the `hyprdots` alias in
`~/.dotfiles-env.sh` before installation begins. `sync.sh` converges the same
entries on later runs, including when the repository has moved.

Both commands create `~/Projects/home` when it is missing and create the
shared environment file if needed. They repair this repo's export and alias,
remove duplicate entries for those keys, and preserve other repos' entries.
They register the current checkout without moving it. The file is the
installed-repository list used by appdots' `home-status`, `home-pull`,
`home-sync`, and `home-doctor`; `bash tests/env.sh` checks registration using
an isolated registry.

The shared environment file is sourced by the appdots-managed shell startup.
After opening a new shell (or sourcing `~/.dotfiles-env.sh`), running
`hyprdots` changes the working directory to `$HYPR_DOTS_DIR` from anywhere.

## Ownership

Hyprdots owns Linux and Omarchy system settings; appdots owns application
configs that work on macOS and Linux alike. Files Omarchy ships or rewrites
stay Omarchy's: hyprdots adds its own `hyprdots-*` file beside them instead.

The exact source-to-target contract is [`config/links.tsv`](config/links.tsv).
Hyprdots manages only:

- Personal Hyprland Lua bindings, opacity, privacy, and square corners.
- Hyprsunset and Hyprland portal configuration, which still use `.conf` files.
- The Omarchy bar layout with `chaz.clock`, imperial `chaz-weather`,
  a 14px Omarchy Shell font base, plus the `chaz.lock` / `chaz.idle` plugins
  and their idle settings.
- The `hypr-opacity-cycle` helper.
- Local push-to-talk dictation and Bluetooth playback recovery with Voxtype
  when the `apps` group is selected.
- Theme pin hooks and the personal override for Omarchy's Remove → Theme menu.
- `hyprdots-bluetooth-software-volume.conf` in WirePlumber's
  `wireplumber.conf.d/`, which makes the system volume work on Bluetooth
  speakers that refuse AVRCP absolute volume. Omarchy's own files in that
  directory (`bluetooth-a2dp-autoconnect.conf`, `kef-lsx-no-suspend.conf`)
  remain Omarchy's.
- Device rules in [`config/udev/`](config/udev/), which `./install.sh` copies
  into `/etc/udev/rules.d/` (see "Keyboard flashing" below).
- Sleep hooks in [`config/system-sleep/`](config/system-sleep/), which
  `./install.sh` copies into `/usr/lib/systemd/system-sleep/` (see "Audio
  after sleep" below).

It deliberately does not manage Ghostty, Neovim, Zsh, Git, Yazi, Starship,
KeePassXC settings, browser profiles, Waybar, UWSM, Alacritty, or broad
Omarchy configuration. Appdots-owned and other foreign links are never
replaced.

## Theme persistence

The [glossary](GLOSSARY.md) defines theme ownership and lifecycle terms.
Operational commands remain here and in the repository's theme skill.

Every Omarchy theme that is not part of the package is pinned in
`config/themes.lock.tsv` by repository and exact commit. Doctor verifies each
source's origin, commit, cleanliness, and links, plus active-theme and preview
freshness. Routine sync restores those pins and refreshes the currently selected
managed theme when needed. It preserves the theme choice and the selected
wallpaper when that file still exists; a removed wallpaper falls back to one
from the updated theme. Repeated syncs with unchanged content skip activation.

`./themes.sh sync` runs just this theme workflow; `./sync.sh` includes it.
Offline runs and runs without a usable desktop defer visual refresh until the
next normal sync. Doctor reports stale or unverified activation and previews.
The first sync establishes local activation evidence, so it may reapply an
already current theme once. See [the manual](MANUAL.md#themes) for recovery.

Community themes use real Git clones at their installed theme paths; personally
authored vault themes share a source checkout with per-theme links. Preserve
that distinction when changing the installation layout.
[ADR-0001](docs/adr/0001-community-theme-checkouts.md) is the canonical explanation
of the security boundary and the tradeoff behind these layouts.

`./themes.sh` owns the lock so it is never edited by hand:

| Command | Effect |
| --- | --- |
| `./themes.sh sync` | Restore committed pins, refresh the current managed theme when needed, and refresh previews. Keeps the lock unchanged. |
| `./themes.sh status` | One line per theme: pinned, unpinned clone, hand-made, empty, or broken link. |
| `./themes.sh pin <slug>` / `--all` | Pin a theme that `omarchy theme install` cloned, in place. Nothing is moved or downloaded. |
| `./themes.sh unpin <slug>` | Drop the pin. The theme stays installed as an unmanaged clone or copy. |
| `./themes.sh remove [slug]` | Uninstall through Omarchy, verify deletion, then drop the pin. Omit the slug for the native removal picker. |
| `./themes.sh unpin --removed <slug>` | Record a known intentional removal that already happened. Refuses an existing directory or symlink; never recreates a vault theme. |
| `./themes.sh update <slug>` / `--all` | Move pins to the tip of each source's default branch and check it out. Review the printed diff command before committing the lock. |
| `./themes.sh rename <old> <new> [commit]` | Adopt a published `themes/<old>` to `themes/<new>` rename using the latest published revision. Update sibling pins and replace the old menu entry. Optionally supply a full commit hash to choose a revision. |
| `./themes.sh adopt <slug> [commit]` | Adopt a reviewed, published vault copy of a pinned community theme. Update shared vault pins, back up the old clone, and install the personal theme link. |
| `./themes.sh draft <slug>` | Move a hand-made theme into the personal drafts repository, push, and pin it. |
| `./themes.sh retire-stock` | Remove recorded stock themes after verifying their pinned personal replacements, and exclude them from package extraction. |

For everyday edits, change the files in `~/Projects/home/omarchy-theme-vault`,
commit and push there, then run `./themes.sh update <slug>` from hyprdots.
If the theme directory was renamed, use `./themes.sh rename <old> <new>`
instead; the script finds the new revision for you. These commands update all
pins sharing that source. Run `./themes.sh sync` to refresh the current managed
theme and previews. Select a different theme with `omarchy theme set <name>`.
Run `./doctor.sh` and commit the resulting `config/themes.lock.tsv` change.
`./sync.sh` restores the pinned revision; it does not advance to newer edits.
After publishing both the vault change and its Hyprdots pin, other machines
need only pull Hyprdots and run sync. The vault owns theme content; Hyprdots
owns installation, so the vault has no separate sync command.

### Theme workflow

1. **Make and test.** Build the theme in `~/.config/omarchy/themes/<slug>/`:
   `colors.toml`, `backgrounds/`, and `preview.png` when every wallpaper is a
   video. Wallpapers show in filename order, so prefix them `1-`, `2-`, and so
   on. Apply with `omarchy theme set <slug>`, and re-run it after each edit.
2. **Save.** `./themes.sh draft <slug>` commits and pushes the theme to the
   vault, pins it, and replaces the local folder with a link. It keeps the
   theme's `preview.png`, `README.md`, `WALLPAPERS.md`, and `UPSTREAM.md`.
3. **Change a saved theme.** Edit it in the vault, commit and push there, then
   run `./themes.sh update <slug>` and `./themes.sh sync`.
4. **Remove.** For a community or unsaved theme, `./themes.sh remove <slug>`.
   For a vault theme, delete it in the vault with `git rm`, commit and push,
   remove its link in `~/.config/omarchy/themes/`, then run
   `./themes.sh unpin --removed <slug>` and `./themes.sh update <any vault slug>`.
5. **Check and commit.** `./themes.sh status` lists anything not yet saved.
   Run `./test.sh` and `./doctor.sh`, then commit and push
   `config/themes.lock.tsv`.

Installing a theme pins it automatically: sync links
`bin/linux/hyprdots-theme-hook.sh` into Omarchy's `theme-set.d` hook
directory, and the hook pins any unmanaged git clone the moment Omarchy
selects it, then sends a notification. Set `HYPRDOTS_THEME_AUTOPIN=0` to opt
out. Either way the pin is only durable once `config/themes.lock.tsv` is
committed. When Omarchy's menu selects a theme that is already pinned, the same
hook records it as activated, so `doctor/themes.sh` does not report it as
unverified.

Removing a theme through **Omarchy → Remove → Theme** also updates its pin
automatically. Sync installs a personal `extensions/omarchy-menu.jsonc`
override that routes that one menu entry through `hyprdots-theme-remove`.
It uses Omarchy's menu selector with the same installed-directory list, calls
`omarchy theme remove` for the selected theme, verifies the path disappeared,
then removes only that theme's pin. Cancelling or a failed removal leaves the
lock unchanged. Vault source files and sibling pins are never removed.
The notification reminds you to commit the lock change; nothing commits itself.

Hyprdots owns that menu file as a whole-file link; other repositories must
not write it. It also carries the CyberOps row for the optional cyberdots
layer, which runs `~/.local/bin/cyberdots-menu` and stays hidden unless
cyberdots has linked that launcher.

Omarchy currently has no theme-removal hook. Direct terminal calls to
`omarchy theme remove` bypass this menu integration; use `./themes.sh remove
<slug>` for the same coordinated removal in a terminal. If you already
removed a theme intentionally, run `./themes.sh unpin --removed <slug>`.
An unexplained missing theme remains drift for doctor and is restored by
sync; there is no automatic pruning of missing pins. The menu override and
helper live entirely in Hyprdots and user configuration, with no packaged
Omarchy files changed.

Personal Ethereal now owns the `ethereal` name. Stock Ethereal is removed,
and One Dark has been replaced by the independent `blue` theme (formerly
`deep-blue` and `blue-sky`). The normal Omarchy theme picker is used; there is
no theme-hiding filter.

`config/retired-stock-themes.txt` records explicitly requested stock removals.
After syncing the same-name personal replacement, run `./themes.sh retire-stock`.
It verifies the pinned vault link, installs a narrow `NoExtract` rule through
`/etc/pacman.d/hyprdots-retired-themes.conf`, and removes only the listed stock
directories. Administrator authentication is required when changes are needed.
The installer refreshes themes again after retirement; doctor detects missing exclusions or restored
stock files. Routine sync remains unprivileged. All other packaged themes are
left intact, and the personal theme receives no packaged overlay on selection.

Themes that predate `colors.toml` are accepted when they ship
`alacritty.toml`, which Omarchy converts on selection. Stock themes under
`/usr/share/omarchy/themes` come with the package and are never pinned.

Draft personal themes share the `omarchy-theme-vault` repository,
identified in the lock by the `personal-drafts` source id. `draft` uses the
working clone next to this repository (override with
`HYPRDOTS_THEME_DRAFTS_DIR`), scaffolds a `README.md` and a `WALLPAPERS.md`
that records the committed wallpapers and their source/license details, and moves every
`personal-drafts` pin to the new commit. A stable, rights-cleared theme should
be promoted to its own public repository named `omarchy-<name>-theme`, then
have its lock entry changed to that canonical source.

Existing unmanaged directories at a newly locked theme path are moved into a
timestamped `~/.local/state/hyprdots/backups/.../themes/` directory before the
managed link is created.

## Monospace font

`config/font.txt` names the monospace family for the whole desktop (FiraCode
Nerd Font). Its package, `ttf-firacode-nerd`, is in
`packages/linux/required.txt`, which every profile installs. `./sync.sh`
compares `omarchy font current` with the declaration and runs
`omarchy font set` only when they differ, so a font chosen from Omarchy's menu
is reverted at the next sync. The setter writes through the Ghostty symlink
into appdots; sync fails if that leaves the tracked file changed.
`doctor/font.sh` checks the package, fontconfig, and Ghostty. Scope is
monospace only, Linux only; appdots installs the font on macOS
([ADR-0002](docs/adr/0002-linux-monospace-font.md)).

## Omarchy shell settings

Omarchy owns `~/.config/omarchy/shell.json` and rewrites it when a setting
changes from its menu or the `omarchy` CLI, so hyprdots does not link it.
`active/omarchy/.config/omarchy/shell.json` holds the settings you want kept:
bar layout, dock, idle, and plugin settings. `./sync.sh` writes each of them
into Omarchy's file and leaves every other key alone; arrays such as a bar
section are replaced whole. `doctor/shell-settings.sh` lists any setting that
differs on screen.

After changing a kept setting from the menu, run `./sync.sh --keep-shell` to
copy the on-screen values into hyprdots, review `git diff`, and commit. Run
`./sync.sh` instead to put the hyprdots values back. To keep a new setting,
add its key to the hyprdots copy first
([ADR-0003](docs/adr/0003-omarchy-shell-settings.md)).

### Bar clock

`chaz.clock` extends Omarchy's clock and keeps its calendar and time zone picker.
Right-click the time or choose **Appearance → Menu Bar → Bar Indicators → Clock**.
The default reads `Wed Dec 16 13:44`. The date presets put the month before the
day and the year before the time, including `Wed Dec 16 2026 1:44 PM` and
`12-16-2026 13:44`. You can still show just the time, pair it with the weekday,
include seconds or show the week number. Left-click opens the calendar and
middle-click selects a time zone.

### Herdr SSH

The padlock beside Herdr on the right of the bar controls incoming SSH on
TCP 22. Hover for status. Left-click or right-click to open the panel.
Only the labeled SSH action changes access. **Network** opens Omarchy’s
network panel. The refresh button updates the details immediately.

The panel shows the machine, login, private LAN address, interface, subnet,
listening addresses, system SSH autostart and Stay Awake status. An open,
highlighted padlock means a listener is running. A closed padlock means
no listener and no SSH autostart. A warning needs attention. These local
checks cannot verify firewall reachability or tell whether the phone has
logged in.

- If the system SSH server is running, the first **Off** stops new logins
  for **all users** and disables its boot startup. Existing system SSH
  sessions can survive. Disconnect those clients separately. Do this from
  the desktop, especially on a machine you also administer remotely.
- **On** uses the existing host keys and port 22. A temporary OpenSSH
  service accepts public keys for your account from the current private
  IPv4 subnet, bound to the address selected at startup. Any key authorized
  for your account can log in. Use a trusted LAN, switch off before changing
  networks, and switch on again after an address change.
- **Off** stops the temporary service and its SSH processes. Herdr's own
  services and workspaces are left alone. The temporary service never
  starts at boot. Installing or syncing the widget changes no SSH settings.
- On another Omarchy machine, authorize the phone's public key locally and
  verify that machine's host fingerprint on the phone. The switch leaves
  UFW alone. If required, allow only TCP 22 from a trusted phone address or
  trusted subnet. Private address ranges also occur on public Wi-Fi.

The switch requests administrator authentication for changes. The command
line equivalent is `herdr-remote on|off|toggle|status`. Status is read-only.

The panel and both success notifications include this reminder.

> Super + Ctrl + I toggles Stay Awake.

Stay Awake pauses automatic locking and idle suspend. Lock the screen
with **Super + Ctrl + L** before stepping away.
Restore normal idle behavior when done. The widget never changes idle
settings or monitors phone sessions.

## Personal packages

Personal packages are the optional `apps` group. The `full` profile (the
default) installs it; `./install.sh core` installs
the desktop layer without it, and `./install.sh add apps` adds it later
([INSTALL.md](INSTALL.md)). They are listed one-per-line in:

- `packages/linux/pacman.txt` for packages available through configured Arch or
  Omarchy repositories.
- `packages/linux/aur.txt` for packages available only from the AUR.

Add package names, not versions. `./install.sh` uses `omarchy pkg add` and
`omarchy pkg aur add`, so installation is idempotent and follows Quattro's
package tooling. Packages already owned by Quattro or appdots must not be
duplicated here.

The personal set includes Signal, Spotify, Typora, Rust, fwupd and Voxtype.
Run `./install.sh list` for the full package list. Terraform and the GitHub CLI moved to
appdots' `devops` add-on group so they can also be installed on machines
without Omarchy. KeePassXC is installed by appdots; neither repository
persists its vault or sensitive settings.

Packages needed only by shell plugins are declared separately in
`config/plugin-requirements.json`. This keeps plugin ownership visible and
prevents those dependencies from being duplicated in the general package
manifests.

## Voice dictation

A full install selects Voxtype in Omarchy. Hold **Right Alt**, wait for the
cue, speak and release to type into the focused window. Review the text
before sending it. The Alt+Space toggle is disabled for this backend.

Whisper runs locally with `medium.en` and Silero voice activity detection.
The user service uses Vulkan when Omarchy detects support and the packaged
worker exists. Otherwise it uses the standard binary. The service has no IP
network access. Recording is capped at 60 seconds. History, failed audio,
undelivered text, meeting detection, clipboard fallback and automatic
submission are disabled. Text you send to an application follows that
application's privacy settings.

Playing media pauses during dictation. The hook waits for transcription to
finish and for the same audio output to settle before resuming the players
it paused. If the original stereo output fails to return within eight seconds
of idle, playback stays paused. See the [manual](MANUAL.md#voxtype) for
checks and vocabulary management.

## Keyboard flashing

`config/udev/50-zsa.rules` lets the person signed in at this computer reach
the ZSA Voyager (vendor `3297`), which Chromium needs to flash it from Oryx and
Keymapp needs as a fallback. Typing works without it; only flashing and live
training need it. It follows ZSA's published rules for the same devices but
grants access through `uaccess` instead of making the keyboard writable by
every account (`MODE 0666`) and needing a `plugdev` group.

`./install.sh` installs it after `udevadm verify` accepts it, reloads udev, and
applies it to a connected keyboard; unplug and replug the keyboard if Chromium
still cannot see it. `bash doctor/udev-rules.sh` checks that the installed copy
matches. The layout link and a copy of Keymapp are kept in `~/Backups/Keyboard/`,
not here. Nothing in this repository ever flashes the keyboard.

## Audio after sleep

After a suspend and resume, PipeWire can leave a Bluetooth speaker silent:
it connects and playback reports success, but nothing plays until PipeWire,
its PulseAudio server, and WirePlumber restart. Reconnecting or re-pairing
the speaker does not help. `config/system-sleep/hyprdots-audio-resume` runs
that restart about five seconds after every resume for each user running
PipeWire; apps that were playing must be reopened. systemd reads sleep hooks
only from `/usr/lib/systemd/system-sleep/`, where Omarchy installs its own,
so the hooks here are all named `hyprdots-*`. `bash doctor/system-sleep.sh`
checks the installed copy. The wikinotes runbook
`docs/runbooks/pipewire-bluetooth-troubleshooting.md` records the diagnosis.

## Personal behavior

- `SUPER+BACKSPACE` cycles transparent, blur, and opaque modes. The selected
  mode is stored in `~/.local/state/hyprdots/opacity-mode` and survives reloads.
- The personal lock screen uses Quattro's PAM/fingerprint service with a blurred
  wallpaper, large clock, date, weather, and lower password field.
- Idle locking occurs after 30 minutes and suspend after 45 minutes. Quattro's
  stay-awake toggle suppresses both.
- `SUPER+ALT+CTRL+W` toggles the repo-owned Chaz Weather panel. Temperatures use
  Fahrenheit, and forecast and update times use AM/PM labels.
- Monitor scaling and input behavior inherit portable Quattro defaults.

## Plugin persistence

Plugins have three ownership tiers:

1. Personal `chaz.*` plugins are source-controlled directly under
   `active/omarchy/.config/omarchy/plugins/`. They are part of the desktop and
   are linked into place by `./install.sh` and `sync.sh`.
2. Selected third-party plugins are recorded by repository and exact commit in
   `config/plugins.lock.tsv`, whether currently enabled or merely kept for
   future use. Sync installs missing checkouts and restores clean checkouts to
   those pins; doctor verifies their origin, commit, and manifest.
3. Any other downloaded plugins are experiments. They remain machine-local and
   are neither removed nor reproduced by this repository.

The lockfile owns installation; `active/omarchy/.config/omarchy/shell.json`
independently owns enabled state, bar placement, and plugin settings, which
sync merges into Omarchy's own file (see [Omarchy shell settings](#omarchy-shell-settings)). This
avoids duplicating activation state. Doctor requires every configured
third-party plugin to be present in the lockfile and, when the shell is
running, confirms that installed plugins match the enabled state in
`shell.json`.

`config/plugin-requirements.json` describes what an enabled plugin needs after
its checkout exists. `bash scripts/setup-plugins.sh` checks only enabled plugins, offers
once to install validated Arch/AUR packages, and prints any remaining manual
steps. Use `--yes` to accept safe package installation without a prompt or
`--no` to print the commands without installing. Declining a hard dependency
leaves the install incomplete and returns a nonzero status.

Authentication, OAuth, payment enrollment, hardware enrollment, tokens,
plugin-provided setup scripts, and user-service creation are never launched
automatically. The helper displays those instructions, and doctor fails only
for a missing runtime requirement while warning about optional integrations.
`sync.sh` remains the routine, non-interactive convergence command and never
installs packages.

Pinned plugins are upgraded deliberately. Fetch and review upstream without
moving the checkout, replace its commit in `config/plugins.lock.tsv`, then run
`./sync.sh` and `./doctor.sh`. A blanket `omarchy plugin update` can move a
managed checkout, but doctor reports the drift and sync restores the recorded
pin. Local edits inside a locked community checkout are never overwritten.

The [plugin walkthrough](MANUAL.md#plugins) includes concrete commands for
fetching, selecting a commit, editing the pin, enabling a plugin, and checking
its dependencies.

Keep a new personal plugin here while its behavior is specific to this desktop.
If it becomes reusable and stable, promote it to one public repository with a
globally unique id, root manifest, README, license, dependency documentation,
tests, and an optional preview. Verify the source plugin's license and
attribution before publishing a customized clone. Marketplace submission is an
optional discovery step after that extraction; the plugin repository remains
its source of truth.

## After an Omarchy upgrade

Run `./sync.sh` and `./doctor.sh`. The Omarchy-based plugins’ `UPSTREAM` files record the
Omarchy version they were cloned from; doctor warns when the installed version
has changed. Rebase the clones against the matching directories under
`/usr/share/omarchy/shell/plugins/`, never by editing packaged files directly.
Doctor also requires the repo-managed bar to contain exactly the widgets from
the installed Quattro default. It counts `chaz.clock`, `chaz-weather` and the
configured AI usage widget as replacements for `omarchy.clock`, `omarchy.weather`
and `omarchy.agents`, respectively.
Rebase `chaz-weather` against the installed Omarchy weather implementation for
shell integration changes. Its existing forecast presentation remains based
on Meteobar, with that project's MIT attribution retained. Widget reordering
and bar-edge changes remain allowed, while a partial or stale widget set fails
visibly instead of silently replacing the default bar.

Chaz Weather fetches Open-Meteo directly through Quickshell and `curl`; it does
not require Meteobar or any weather-specific AUR package. Its plugin-specific
location, icon, color, unit, and refresh settings remain unchanged. Automatic
location tries ipinfo.io then ipwho.is, matching the former 0.5.4 backend.
The private cache is under `$XDG_CACHE_HOME/chaz-weather` (normally
`~/.cache/chaz-weather`), separated by location and units. Fresh data is reused
for 60 seconds; failed fetches retain the last good forecast with a stale mark.
No location or cache contents belong in Git.

The weather `UPSTREAM` record separates the Omarchy fetching architecture from
its Meteobar presentation and behavior references. `bash tests/weather.sh`
checks stored synthetic reference output and exercises the QML service offline,
including cache recovery and settings changes during requests. It needs Node,
Python 3, and Quickshell for tests; Node and Python are not weather runtime
dependencies. After an upgrade, preserve those comparisons and inspect the live
panel before advancing the recorded baseline.

## Privacy boundary

Never commit vaults, KeePassXC configuration, KeeShare keys, browser profiles or
bookmarks, account tokens, SSH keys, Wi-Fi profiles, weather locations, or
machine runtime state. Package names and non-secret desktop preferences are
appropriate to persist.
