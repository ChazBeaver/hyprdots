"""Merge the Voxtype policy without replacing local vocabulary or unrelated keys."""
import os
from pathlib import Path
import sys
import tempfile
import tomllib

import tomlkit

POLICY = Path(__file__).resolve().parents[1] / "config/voxtype"
STOCK = Path("/usr/share/omarchy/default/voxtype/config.toml")


def merge(table, policy):
    for key, value in policy.items():
        if isinstance(value, dict):
            if key not in table:
                table[key] = tomlkit.table()
            merge(table[key], value)
        else:
            table[key] = value


def settings(path, check):
    if path.is_symlink() or path.parent.is_symlink():
        raise ValueError("Refusing a linked Voxtype configuration")
    original = path.read_bytes() if path.exists() else None
    if check and original is None:
        raise ValueError("Missing Voxtype configuration")
    document = tomlkit.parse(original if original is not None else STOCK.read_bytes())
    before = document.unwrap()
    desired = tomllib.loads((POLICY / "settings.toml").read_text())
    hook = before.get("output", {}).get("pre_recording_command")
    managed = desired["output"]["pre_recording_command"]
    if hook and hook != managed:
        raise ValueError("Move the existing output.pre_recording_command aside before syncing")
    merge(document, desired)
    if original is not None and before == document.unwrap():
        return "current"
    if check:
        raise ValueError("Managed Voxtype settings have drifted")
    rendered = tomlkit.dumps(document)
    if tomllib.loads(rendered) != document.unwrap():
        raise ValueError("Could not verify merged Voxtype configuration")
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as tmp:
        tmp.write(rendered.encode())
    try:
        if path.is_symlink() or (path.read_bytes() if path.exists() else None) != original:
            raise ValueError("Voxtype configuration changed during sync")
        os.replace(tmp.name, path)
    finally:
        Path(tmp.name).unlink(missing_ok=True)
    return "changed"


if __name__ == "__main__":
    try:
        print(settings(Path(sys.argv[2]), sys.argv[1] == "check"))
    except (ValueError, TypeError, OSError, tomlkit.exceptions.TOMLKitError) as exc:
        sys.exit(f"Voxtype settings: {exc}")
