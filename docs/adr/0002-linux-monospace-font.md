# Hyprdots owns the Linux monospace font

Status: accepted.
Decided: 2026-12-06. Recorded: 2026-12-06.

On a freshly rebuilt Omarchy machine the system monospace font remained
Omarchy's default, JetBrains Mono, although FiraCode Nerd Font was installed.
Installing a font package does not select it: Omarchy reads the selection from
the user's fontconfig, which only `omarchy font set` writes. No repository
called it.

Hyprdots declares the desired monospace family in `config/font.txt` and owns
the Linux `ttf-firacode-nerd` package as a required part of its always-installed
desktop, not the optional `apps` group. Sync applies the family through
`omarchy font set` only when `omarchy font current` differs, so an unchanged
machine sees no shell restart or terminal reload. Scope is monospace only;
proportional interface and website fonts are left to Omarchy and applications.

Appdots keeps the macOS Homebrew cask unchanged and stops declaring the font
on Linux, so one repository owns each platform's package and macOS is
unaffected. Appdots' shared Ghostty configuration keeps naming the same
family on both platforms.

Alternatives considered: keeping the package in appdots left the Omarchy
desktop dependent on appdots' `full` profile; writing fontconfig directly
from Hyprdots would have skipped Omarchy's terminal updates and hook. The
accepted setter writes through the Ghostty symlink into the appdots checkout,
so sync must prove that tracked file is unchanged after applying the font.

Omarchy's setter also drops Alacritty `style` keys with a greedy substitution.
Hyprdots does not own Alacritty configuration and does not work around it;
the defect is reported upstream.

Requirements and verification: [font convergence brief](../plans/font-convergence.md).
