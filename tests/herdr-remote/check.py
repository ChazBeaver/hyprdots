"""Fixture-only tests, including the exact commands passed to polkit."""
import importlib.util
import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("remote", Path(__file__).resolve().parents[2] / "bin/linux/herdr-remote.py")
remote = importlib.util.module_from_spec(spec)
spec.loader.exec_module(remote)
authorize = remote.authorize

LAN = [{"dst": "default", "dev": "en3", "prefsrc": "10.5.6.7"},
       {"dst": "10.5.6.0/24", "prefsrc": "10.5.6.7", "dev": "en3", "protocol": "kernel", "scope": "link"}]
LISTEN = "LISTEN 0 128 10.5.6.7:22 0.0.0.0:*"


def units(active=False, boot=False, managed=False, socket=False):
    def unit(name, up, enabled):
        return (f"Id={name}\nLoadState=loaded\nActiveState={'active' if up else 'inactive'}"
                f"\nUnitFileState={'enabled' if enabled else 'disabled'}")
    return "\n\n".join([unit(remote.STANDARD, active, boot), unit(remote.UNIT, managed, False),
                         unit("sshd.socket", socket, socket), unit("ssh.socket", False, False)])


class Remote(unittest.TestCase):
    def setUp(self):
        # Block all subprocesses unless the test explicitly supplies a reply.
        self.run = self.enterContext(patch.object(remote.subprocess, "run", side_effect=AssertionError))
        self.read = self.enterContext(patch.object(remote, "read"))
        self.auth = self.enterContext(patch.object(remote, "authorize"))
        self.enterContext(patch.object(remote, "USER", "tester"))
        self.enterContext(patch.object(remote.os, "getuid", return_value=1001))
        self.enterContext(patch.object(Path, "is_file", return_value=True))

    def test_read_only(self):
        for service, listener, expected in [
            (units(), "", "off"), (units(boot=True), "", "boot"),
            (units(True, True), LISTEN, "standard-boot"),
            (units(True), LISTEN, "standard"), (units(managed=True), LISTEN, "on"),
            (units(socket=True), "", "conflict"), (units(), LISTEN, "conflict"),
            (units(), "LISTEN 0 128 [::]:22 [::]:*", "conflict"),
            (units(managed=True), "", "mixed"), (units(True), "", "conflict"),
        ]:
            self.read.side_effect = [service, listener]
            self.assertEqual(remote.status()["state"], expected)
            self.assertEqual(self.read.call_args.args, ("/usr/bin/ss", "-Hltn", "sport = :22"))
        self.auth.assert_not_called()

    def test_panel_details(self):
        self.read.side_effect = [units(True, True), LISTEN, json.dumps(LAN)]
        info = remote.status() | remote.desktop_details()
        self.assertEqual(info["state"], "standard-boot")
        self.assertEqual(info["listeners"], ["10.5.6.7:22"])
        self.assertEqual(info["boot"], "enabled")
        self.assertEqual((info["address"], info["subnet"], info["interface"], info["user"]),
                         ("10.5.6.7", "10.5.6.0/24", "en3", "tester"))
        self.assertTrue(info["awake"])
        self.read.side_effect = [units(managed=True), LISTEN, "[]"]
        with patch.object(Path, "is_file", return_value=False):
            offline = remote.status() | remote.desktop_details()
        self.assertNotIn("address", offline)
        self.assertEqual(offline["target"], "tester@10.5.6.7:22")
        self.assertFalse(offline["awake"])
        self.auth.assert_not_called()

    def test_start(self):
        self.read.side_effect = ["valid key", json.dumps(LAN), "ListenAddress 10.5.6.7:22\nAllowUsers tester@10.5.6.0/24",
                                 units(managed=True), LISTEN]
        self.assertEqual(remote.change("on", "off")["target"], "tester@10.5.6.7:22")
        args = self.auth.call_args.args[1:]
        self.assertEqual(args[0], "/usr/bin/systemd-run")
        for option in ("-oAllowUsers=tester@10.5.6.0/24", "-oListenAddress=10.5.6.7",
                       "-oAuthenticationMethods=publickey", "-oPasswordAuthentication=no",
                       "-oKbdInteractiveAuthentication=no", "-oPermitRootLogin=no",
                       "--property=KillMode=control-group", "--unit=" + remote.UNIT):
            self.assertIn(option, args)
        self.assertEqual(self.auth.call_count, 1)

    def test_off(self):
        for state, expected in [("standard-boot", ("disable", "--now", remote.STANDARD)),
                                ("boot", ("disable", "--now", remote.STANDARD)),
                                ("standard", ("stop", remote.STANDARD)), ("on", ("stop", remote.UNIT))]:
            self.read.side_effect = [units(), ""]
            self.assertEqual(remote.change("off", state)["state"], "off")
            self.assertEqual(self.auth.call_args.args[1:], ("/usr/bin/systemctl", *expected))

    def test_never_guess(self):
        for state in ("boot", "standard", "standard-boot", "mixed", "conflict"):
            with self.assertRaises(RuntimeError):
                remote.change("on", state)
        with self.assertRaises(RuntimeError):
            remote.change("off", "conflict")
        for routes in ([], [LAN[0]], [LAN[0], dict(LAN[1], dst="0.0.0.0/0")],
                       [dict(LAN[0], prefsrc="198.51.100.2"), dict(LAN[1], dst="198.51.100.0/24", prefsrc="198.51.100.2")]):
            self.read.side_effect = ["valid key", json.dumps(routes)]
            with self.assertRaises(RuntimeError):
                remote.start()
        self.read.side_effect = ["valid key", json.dumps(LAN),
                                 "ListenAddress 10.5.6.7:22\nListenAddress 0.0.0.0:22\nAllowUsers tester@10.5.6.0/24"]
        with self.assertRaises(RuntimeError):
            remote.start()
        self.read.side_effect = [""]
        with self.assertRaises(RuntimeError):
            remote.start()
        self.auth.assert_not_called()

    def test_graphical_authorization(self):
        self.run.side_effect = None
        with patch.object(remote.sys.stdin, "isatty", return_value=False):
            authorize("Close SSH", "/usr/bin/systemctl", "stop", remote.UNIT)
        expected = ["/usr/bin/systemctl", "stop", remote.UNIT]
        self.assertEqual(self.run.call_args_list[0].args[0],
                         ["/usr/bin/omarchy-shell", "-q", "omarchy.polkit", "expect",
                          " ".join(expected), "Close SSH"])
        self.assertEqual(self.run.call_args_list[1].args[0], ["/usr/bin/pkexec", *expected])

    def test_cancelled_or_still_open(self):
        self.auth.side_effect = subprocess.CalledProcessError(126, "pkexec")
        with self.assertRaises(subprocess.CalledProcessError):
            remote.change("off", "on")
        self.auth.side_effect = None
        self.read.side_effect = [units(), LISTEN]
        with self.assertRaises(RuntimeError):
            remote.change("off", "on")


if __name__ == "__main__":
    unittest.main()
