# Unattended Hyprdots installation

`./install.sh` is the one entry point, by hand or from Setupdots. It handles backups, declared packages,
registration, links, pinned themes/plugins, stock-theme retirement, and enabled
plugin dependencies, then runs `doctor.sh`, which must pass. Unattended plugin
setup runs with `--yes`. Routine sync remains available. Calling `install.sh`
with no arguments prints help and installs nothing. There is no separate
bootstrap script any more.

## Profiles

The desktop layer (Hyprland config, pinned themes and plugins, and plugin
dependencies, plus the packages it needs in `packages/linux/required.txt`)
always installs as a whole. The personal packages in
`packages/linux/pacman.txt` and `aur.txt` form the one optional group, `apps`.

| Profile | Installs |
| --- | --- |
| `full` (default) | The desktop layer and the `apps` group. |
| `core` | The desktop layer only. |

```bash
./install.sh list           # the menu; changes nothing
./install.sh full           # the desktop and the personal apps
./install.sh core           # the desktop without personal apps
./install.sh add apps       # add the apps later
./install.sh remove apps    # stop installing and checking them
```

Run from a terminal, these ask for your sudo password once, up front. Add
`--non-interactive` for a fully unattended run, which is also what Setupdots
uses; it needs sudo that works without a password (Setupdots'
`scripts/unattended-sudo.sh` can grant and remove that) and, like every
Hyprdots install, a logged-in desktop session. The option forms
(`--profile`, `--with`, `--without`, `--list`, `--check`) mean the same.

`--profile` starts a fresh selection; `--with` and `--without` adjust the
recorded one. Leaving `apps` out does not uninstall packages. An unknown
profile or group stops with exit 2 before anything changes. The selection is
recorded in `$XDG_STATE_HOME/hyprdots/selection`, outside Git; a machine with
no record is treated as `full`. Hyprdots always installs its packages, so
`--packages check` is rejected. DevOps tools such as Terraform and the GitHub
CLI are owned by appdots' `devops` group, not by this repository.

With `apps` selected, the installer uses Omarchy to make Voxtype the
dictation backend and enable its user service. Allow about 1.5 GB of
downloads for the English Whisper model and Silero when missing. An
existing full machine can pick up the new dependencies with
`./install.sh reinstall`. Sync alone never installs packages or downloads
models. A fresh `core` install leaves dictation alone. Removing `apps` stops
management and leaves any installed service, settings and models in place.

## Prerequisites and ownership

Use Linux with Omarchy Quattro already installed, updated, and rebooted when
required. Run as the desktop user from a logged-in Hyprland session with usable
session variables and sockets. macOS and offline/deferred activation are
rejected. Git, Python 3, jq, sudo, pacman, Omarchy, and hyprctl must be available;
yay is required by the enabled AUR plugin dependencies.

Preflight checks known pending updates in the **existing** pacman database,
Omarchy's reboot marker, kernel mismatch, and a replaced running Hyprland
executable. It does not refresh the database or prove that remote packages are
current. Setupdots must complete the supported Omarchy update/reboot sequence
before invoking this installer. No OS update or reboot runs here.

Preflight validates pinned sources and checks Git access, including the vault's
recorded remote. It does not prove that every pinned commit is retrievable;
actual checkout failures remain installation errors. Package additions use
`sudo -n` and existing databases; yay receives `--noconfirm`, non-interactive
sudo flags, and no background sudo loop. The existing stock-theme retirement
helper uses `sudo -n` in this mode and never falls back to graphical pkexec.
Prepare authorization for those operations before the run.

Hyprdots continues to own installed theme checkouts and pins. Registering an
editable theme-vault clone is a separate operation. Setupdots owns the first
theme choice and other initial preferences; this installer does not introduce
a static default theme. Device rules for flashing the ZSA Voyager are installed
from `config/udev/` with `sudo -n` in this mode; preflight checks that
authorization. The monospace font package from `packages/linux/required.txt`
is installed on every profile, and sync selects the family in
`config/font.txt` ([ADR-0002](docs/adr/0002-linux-monospace-font.md)).

## Calling contract

```bash
./install.sh --list
./install.sh --check [--profile NAME] [--with apps] [--without apps]
./install.sh --non-interactive [the same selection options]
# Optional parent directory for this run's private logs:
./install.sh --non-interactive --log-dir /path/outside/git/install-logs
./install.sh --help
```

Run as the intended user, not root. Python 3 is required for this entrypoint.
`--check` runs prerequisites only, without registration, installation, or log
files. It is not a simulation of package resolution or a guarantee of eventual
success. A normal run checks prerequisites again, then installs and verifies.
There is no automatic rollback: after a failure, inspect the log, resolve the
reported prerequisite or drift, and rerun. Successful stages are not skipped
based on a past receipt.

The installer runs stages with stdin closed and no controlling terminal,
disables Git/SSH credential prompts, and stops at the first failed stage.
It never asks for a sudo password or grants privileges. Prepare required Git
credentials, SSH host keys, and non-interactive privilege access before calling
it. A terminal's cached sudo authorization may not apply to a detached process.

Logs default to `$XDG_STATE_HOME/hyprdots/install-logs/run-*/`, or
`~/.local/state/hyprdots/install-logs/run-*/`. The printed run directory is
private (0700); `output.log` and `result.json` are private (0600). Keep custom
log directories outside Git. The JSON records the repository, overall exit
code, and each attempted stage's exit code. It is a troubleshooting record,
not proof that later configuration still matches. No environment dump or
shell tracing is enabled. A lock prevents concurrent runs of this repository.

Exit zero means all stages passed. Child failures retain their nonzero exit
status. The entrypoint itself uses 2 for invalid arguments, 3 for a detected
reboot/session-restart prerequisite, 4 for missing prerequisites, 75 for an
already-running installer, and 130/143 for interruption. Other failures are
nonzero; callers must never interpret an unrecognized nonzero value as success.
A failure before log creation is reported on stderr and may have no run record.

Personal files and browser bookmarks are outside this installer. Their transfer
and import remain a separate future Setupdots project milestone.
