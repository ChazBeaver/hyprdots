# Hyprdots merges Omarchy shell settings instead of linking the file

Status: accepted.
Decided: 2026-12-09. Recorded: 2026-12-09.

Hyprdots linked `~/.config/omarchy/shell.json` to its own copy so that the
shell's writes landed in the repository. Omarchy's own setters (the menu and
`omarchy dock visibility`, for example) replace the file instead of writing
through it, which silently turned the link into a separate file. Later
repository changes, such as adding the camera widget on December 6, then never
reached the desktop, and doctor could only report a blocked link.

Omarchy now owns the live file. Hyprdots keeps the intended settings in
`active/omarchy/.config/omarchy/shell.json`, which is no longer listed in
`config/links.tsv`. A setting is any path in that copy that leads to a
non-object value; arrays such as a bar section's widget list are one value.
Sync writes each declared setting into the live file and leaves keys that
Omarchy adds (tray, dock position, and other defaults) alone. Doctor reports
each declared setting whose live value differs. `./sync.sh --keep-shell`
copies the live value of each declared setting back into the hyprdots copy for
review and commit; it never adds Omarchy-only keys. The first sync after this
change turns the old link into a real, private file with the same content.

This follows the global rule to persist intended keys with a merge step when a
tool rewrites a file.

Alternatives considered: keeping the link and copying the live file back on
sync would keep breaking on every menu change and, as on December 9, could
overwrite newer repository changes with an older live file. Tracking a
separate hand-written list of keys would duplicate what the copy already says.
