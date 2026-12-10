# Hyprdots agent instructions

Hyprdots is the personal layer over an Omarchy Quattro install: Hyprland Lua
config, the Omarchy shell bar and personal plugins, pinned community plugins
and themes, and a short package list. The desktop layer always installs as a
whole; the package list is the one optional group, `apps`, which the `core`
profile leaves out. `README.md` explains the design; this file covers only
what an agent must do differently here.

## Boundaries

- Never edit anything under `/usr/share/omarchy/`. Read it freely. The only
  exception is the explicitly recorded stock-theme removals in
  `config/retired-stock-themes.txt`, applied through `./themes.sh retire-stock`.
- Ownership split: hyprdots owns Linux and Omarchy system settings (the
  desktop, the audio stack, Bluetooth, sleep hooks, device rules); appdots
  owns application configs meant to work on macOS and Linux alike. A setting
  that only makes sense on this Linux desktop belongs here even when it
  configures a single program, such as a WirePlumber rule.
- Never take over a file Omarchy ships or rewrites. Before adding a path
  under `~/.config`, check `/usr/share/omarchy/config/`,
  `/usr/share/omarchy/default/`, and Omarchy's migrations for the same
  file; add a separate `hyprdots-*` file beside Omarchy's instead (for
  example in `wireplumber.conf.d/`) and leave Omarchy's in place.
- `config/links.tsv` lists the paths installed into the home directory.
  Libraries, tests, and documentation supporting those paths also belong here.
  Application configs belong to appdots; global agent rules and portable
  skills belong to agentdots. Repository procedures belong in `.agents/skills/`.
- Device rules go in `config/udev/` and are installed only by
  `scripts/install-udev-rules.sh` during `./install.sh`; never write to
  `/etc/udev/rules.d/` another way, and never flash a device as a test.
- Sleep hooks go in `config/system-sleep/`, named `hyprdots-*`, and are
  installed only by `scripts/install-sleep-hooks.sh` during `./install.sh`
  into `/usr/lib/systemd/system-sleep/`; never suspend the machine as a test.
- Personal desktop packages go in `packages/linux/pacman.txt` or `aur.txt`,
  one name per line; together they are the `apps` group. Only packages the
  always-installed desktop needs go in `packages/linux/required.txt`, which
  every profile installs (today the FiraCode font, per ADR-0002). Cross-platform
  command-line tools, including DevOps tools such as Terraform and the GitHub
  CLI, belong to appdots' groups, never here: one repository owns each
  program, and `doctor/packages.sh` fails on overlap.
- Profiles are in `packages/profiles.txt` (`full = apps`, `core =`). Config,
  themes, and plugins depend on each other and are not selectable; do not
  split them into groups without a decision from the user. The machine's
  selection is recorded outside Git in `$XDG_STATE_HOME/hyprdots/selection`
  and changed only through `./install.sh`; read it through `lib/selection.sh`.
- Do not commit or push unless asked. Leave changes in the working tree and
  offer a Conventional Commit message labeled with the repository name.
- Never write secrets, tokens, or machine-local state into the repo.

## Verify every change

```bash
./test.sh            # run every self-contained fixture suite; no network
./sync.sh            # after changing managed paths, configuration, or pins
./doctor.sh          # read-only drift check; must end with "All checks passed"
hyprctl reload && hyprctl configerrors   # after any change under active/omarchy/.config/hypr
```

`./install.sh` installs packages and changes the desktop. Do not run an
install (`./install.sh` with a profile, `add`, `remove`, or `reinstall`) to
test a change; `./install.sh list` and `./install.sh check` are read-only.

A manual install asks for sudo once through `lib/sudo-once.sh`; the unattended
form (`--non-interactive`) must never prompt.

Four commands are meant for the user: `install.sh`, `sync.sh`, `doctor.sh`,
and `themes.sh`. Everything else that runs lives under `scripts/` (the
install steps, backup, plugin setup) and is called by those. Do not add
another top-level script; extend one of the four.
Fixture tests run without a desktop session. Sync activates managed changes;
doctor checks the installed machine and needs access to live desktop sockets.
`MANUAL.md` describes the individual suites and diagnostic checks.

## Themes

For theme ownership and lifecycle work, read [GLOSSARY.md](GLOSSARY.md).
Before changing theme checkout or link layout, read
[ADR-0001](docs/adr/0001-community-theme-checkouts.md) and surface any conflict
with that decision before implementing a different layout.

- `config/themes.lock.tsv` is machine-written. Use `./themes.sh` (`status`,
  `pin`, `unpin`, `update`, `draft`); never edit the lock by hand.
- A community theme must be a real git clone at
  `~/.config/omarchy/themes/<slug>`, never a symlink; ADR-0001 explains why.
- Hand-made themes are persisted only through `./themes.sh draft`, which moves
  them into the personal drafts repository. Stock themes are never pinned.
- Full procedure: `.agents/skills/hyprdots-themes/SKILL.md`.

## Font

`config/font.txt` declares the Linux monospace family; sync applies it with
`omarchy font set` only on drift. Read
[ADR-0002](docs/adr/0002-linux-monospace-font.md) before changing font
ownership or scope; macOS fonts stay with appdots.

## Plugins

- `config/plugins.lock.tsv` pins third-party plugins by commit;
  `active/omarchy/.config/omarchy/shell.json` owns enabled state and bar
  placement. Change both when adding a plugin, and record package needs in
  `config/plugin-requirements.json`.
- That `shell.json` is merged into Omarchy's live file, never linked; Omarchy
  replaces the live file on every menu change. Do not add it back to
  `config/links.tsv`. Read [ADR-0003](docs/adr/0003-omarchy-shell-settings.md)
  before changing how shell settings are applied.
- Personal `chaz.*` plugins are edited in place under `active/omarchy/`.
- After an Omarchy update, or when doctor reports a stale plugin baseline,
  follow `.agents/skills/hyprdots-plugins/SKILL.md`.

## Code conventions

- Bash with `set -euo pipefail` and `IFS=$'\n\t'`; log through `lib/log.sh`
  helpers rather than bare `echo`.
- Library files under `lib/` are sourced, never executed. Each `doctor/*.sh`
  is a standalone read-only check that exits non-zero on drift.
- Validate every value read from a manifest before using it in a path.
