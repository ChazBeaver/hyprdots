#!/usr/bin/python3 -I
"""Control incoming SSH for Herdr on an Omarchy desktop. Never elevate this script."""
import argparse
import ipaddress
import json
import os
from pathlib import Path
import pwd
import re
import subprocess
import sys

UNIT = "hyprdots-herdr-ssh.service"
STANDARD = "sshd.service"
SOCKETS = ("sshd.socket", "ssh.socket")
PRIVATE = tuple(map(ipaddress.ip_network, ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")))
USER = pwd.getpwuid(os.getuid()).pw_name


def read(*argv):
    result = subprocess.run(argv, capture_output=True, text=True, check=True, timeout=5)
    # ss can fall back to an incomplete /proc view on netlink errors.
    if argv[0] == "/usr/bin/ss" and result.stderr.strip():
        raise RuntimeError(result.stderr.strip())
    return result.stdout.strip()


def authorize(reason, *argv):
    # Only system binaries cross the privilege boundary. Never run a shell,
    # a file from the checkout or a command built from display text as root.
    if sys.stdin.isatty():
        subprocess.run(["/usr/bin/sudo", *argv], check=True)
    else:
        subprocess.run(["/usr/bin/omarchy-shell", "-q", "omarchy.polkit", "expect",
                        " ".join(argv), reason], timeout=5)
        subprocess.run(["/usr/bin/pkexec", *argv], check=True)


def lan():
    routes = json.loads(read("/usr/bin/ip", "-j", "-4", "route", "show"))
    defaults = sorted((r for r in routes if r.get("dst") == "default"),
                      key=lambda r: r.get("metric", 0))
    if not defaults or (len(defaults) > 1 and defaults[0].get("metric", 0) == defaults[1].get("metric", 0)):
        raise RuntimeError("No unique default IPv4 route.")
    default = defaults[0]
    candidates = set()
    for route in routes:
        if (route.get("scope") != "link" or route.get("protocol") != "kernel"
                or route.get("dev") != default.get("dev") or not route.get("prefsrc")):
            continue
        source = ipaddress.IPv4Address(route["prefsrc"])
        network = ipaddress.IPv4Network(route["dst"])
        if (default.get("prefsrc", str(source)) == str(source) and source in network
                and any(network.subnet_of(block) for block in PRIVATE)):
            candidates.add((source, network))
    if len(candidates) != 1:
        raise RuntimeError("No unambiguous private IPv4 LAN on the default route.")
    source, network = candidates.pop()
    return source, network, default["dev"]


def status():
    raw = read("/usr/bin/systemctl", "show", "-p", "Id,LoadState,ActiveState,UnitFileState",
               "--", STANDARD, UNIT, *SOCKETS)
    units = {}
    for block in raw.split("\n\n"):
        props = dict(line.split("=", 1) for line in block.splitlines())
        units[props["Id"]] = props
    standard, remote = units[STANDARD], units[UNIT]
    sockets = [units[name] for name in SOCKETS]
    tcp = read("/usr/bin/ss", "-Hltn", "sport = :22").splitlines()
    if any(not line.startswith("LISTEN") for line in tcp):
        raise RuntimeError("Cannot interpret TCP listener status.")
    listening = [line.split()[3] for line in tcp]
    boot = standard["UnitFileState"] in ("enabled", "enabled-runtime")
    running = standard["ActiveState"] == "active"
    managed = remote["ActiveState"] == "active"
    target = ""
    if (any(s["ActiveState"] != "inactive" or s["UnitFileState"].startswith("enabled")
            for s in sockets) or standard["LoadState"] != "loaded"
            or standard["UnitFileState"] not in ("disabled", "enabled", "enabled-runtime")
            or any(u["ActiveState"] not in ("inactive", "failed", "active")
                   for u in (standard, remote))):
        state = "conflict"
    elif managed:
        state = "on" if len(listening) == 1 and not (running or boot) else "mixed"
        if state == "on":
            target = f"{USER}@{listening[0]}"
    elif running:
        state = ("standard-boot" if boot else "standard") if listening else "conflict"
    elif listening:
        state = "conflict"
    elif boot:
        state = "boot"
    else:
        state = "off"
    return dict(state=state, target=target, listeners=listening, boot=standard["UnitFileState"])


def desktop_details():
    # Losing the route must never hide an open listener or block the Off action.
    info = dict(host=os.uname().nodename, user=USER,
                awake=(Path.home() / ".local/state/omarchy/indicators/stay-awake").is_file())
    try:
        address, network, interface = lan()
    except (KeyError, ValueError, RuntimeError, OSError, subprocess.SubprocessError):
        return info
    return dict(info, address=str(address), subnet=str(network), interface=interface)


def start():
    if not re.fullmatch(r"[a-z_][a-z0-9_-]*", USER) or os.getuid() == 0:
        raise RuntimeError("Run as your normal desktop user.")
    keys = Path.home() / ".ssh/authorized_keys"
    if not keys.is_file() or not read("/usr/bin/ssh-keygen", "-lf", str(keys)):
        raise RuntimeError("Authorize your phone's public key in ~/.ssh/authorized_keys first.")
    address, network, _ = lan()
    account = f"{USER}@{network}"
    options = ["-4", "-p", "22", f"-oListenAddress={address}", f"-oAllowUsers={account}",
               "-oAuthenticationMethods=publickey", "-oPasswordAuthentication=no",
               "-oKbdInteractiveAuthentication=no", "-oPermitRootLogin=no", "-oPidFile=none"]
    # ListenAddress and AllowUsers accumulate across config files. Refuse
    # extra entries instead of accidentally listening beyond this LAN.
    config = read("/usr/bin/sshd", "-G", *options).splitlines()
    for key, value in (("listenaddress", f"{address}:22"), ("allowusers", account)):
        values = [line.split(None, 1)[1] for line in config if line.lower().startswith(key + " ")]
        if values != [value]:
            raise RuntimeError(f"Conflicting {key} in sshd configuration.")
    authorize(f"Herdr — allow key-only SSH for {account} on {address}:22",
              "/usr/bin/systemd-run", "--quiet", "--collect", f"--unit={UNIT}",
              "--service-type=notify", "--property=KillMode=control-group",
              "--property=Wants=sshdgenkeys.service", "--property=After=sshdgenkeys.service",
              "/usr/bin/sshd", "-D", "-e", *options)


def change(action, before):
    if action == "on":
        if before == "off":
            start()
        elif before != "on":
            raise RuntimeError("Close existing SSH access before starting Herdr SSH.")
    elif before in ("on", "mixed"):
        authorize("Herdr — stop temporary SSH and disconnect its clients",
                  "/usr/bin/systemctl", "stop", UNIT)
    elif before in ("standard-boot", "boot"):
        authorize("Herdr — stop system SSH and disable SSH at boot",
                  "/usr/bin/systemctl", "disable", "--now", STANDARD)
    elif before == "standard":
        authorize("Herdr — stop system SSH for all users",
                  "/usr/bin/systemctl", "stop", STANDARD)
    elif before != "off":
        raise RuntimeError("Check port 22 and SSH socket activation.")
    after = status()
    if after["state"] != action:
        raise RuntimeError(f"Could not verify {action}. Current SSH state is {after['state']}.")
    return after


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", nargs="?", choices=("on", "off", "toggle", "status"), default="status")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    current = status()
    if args.action == "toggle":
        args.action = "on" if current["state"] == "off" else "off"
    if args.action != "status":
        current = change(args.action, current["state"])
    if args.json:
        print(json.dumps(current | desktop_details()))
    else:
        labels = {
            "off": "Off. No listener on port 22. SSH autostart is disabled.",
            "on": f"Listening at {current['target']} (key-only).",
            "standard": "System SSH is listening on port 22.",
            "standard-boot": "System SSH is listening on port 22 and starts at boot.",
            "boot": "Port 22 is closed, but system SSH starts at boot.",
            "mixed": "Temporary SSH is running. Check for other listeners or SSH autostart.",
            "conflict": "Cannot verify access. Check SSH services, socket activation and port 22.",
        }
        print("Herdr SSH — " + labels[current["state"]])


if __name__ == "__main__":
    try:
        main()
    except (KeyError, IndexError, ValueError, RuntimeError, OSError, subprocess.SubprocessError) as error:
        sys.exit(f"Herdr SSH — {error}")
