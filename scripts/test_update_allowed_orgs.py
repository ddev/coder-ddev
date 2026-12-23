"""Tests for update-allowed-orgs, with a stub systemctl and a temporary /etc/coder.d."""

import os
import pathlib
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).with_name("update-allowed-orgs")
VAR = "CODER_OAUTH2_GITHUB_ALLOWED_ORGS"

SYSTEMCTL = """#!/bin/bash
echo "$*" >> "$STUB_DIR/calls"
case "$1" in
  show) [ -e "$STUB_DIR/no-dropin" ] || echo "EnvironmentFiles=$CONFIG_DIR/allowed-orgs.env (ignore_errors=no)" ;;
  restart) if grep -q broken "$CONFIG_DIR/allowed-orgs.env"; then exit 1; fi ;;
esac
"""


class UpdateAllowedOrgs(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dir = pathlib.Path(temp.name)
        self.env_file = self.dir / "allowed-orgs.env"
        stub = self.dir / "bin" / "systemctl"
        stub.parent.mkdir()
        stub.write_text(SYSTEMCTL)
        stub.chmod(0o755)
        (self.dir / "coder.env").write_text(f"CODER_SECRET=x\n{VAR}=ddev,coder-ddev-com,old\n")

    def run_script(self, orgs, *args):
        list_file = self.dir / "list.txt"
        list_file.write_text(orgs)
        env = dict(
            os.environ,
            CONFIG_DIR=str(self.dir),
            STUB_DIR=str(self.dir),
            PATH=f"{self.dir / 'bin'}:{os.environ['PATH']}",
        )
        return subprocess.run(
            [str(SCRIPT), "--file", str(list_file), *args], env=env, capture_output=True, text=True
        )

    def restarts(self):
        calls = self.dir / "calls"
        return calls.read_text().splitlines().count("restart coder") if calls.exists() else 0

    def test_writes_the_list_and_restarts_once(self):
        orgs = "# comment\nddev\n\ncoder-ddev-com  # individuals\n  New-Org\n"
        result = self.run_script(orgs)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("remove old", result.stdout)
        self.assertIn("add New-Org", result.stdout)
        self.assertIn(f"{VAR}=ddev,coder-ddev-com,New-Org\n", self.env_file.read_text())
        self.assertEqual(self.restarts(), 1)

        result = self.run_script(orgs)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("up to date", result.stdout)
        self.assertEqual(self.restarts(), 1)

    def test_check_changes_nothing(self):
        result = self.run_script("ddev\ncoder-ddev-com\n", "--check")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("remove old", result.stdout)
        self.assertFalse(self.env_file.exists())
        self.assertEqual(self.restarts(), 0)

    def test_rejects_bad_lists(self):
        for orgs, message in [
            ("", "not a GitHub organization name"),
            ("ddev\n", "must contain coder-ddev-com"),
            ("ddev\ncoder-ddev-com\nbad org\n", "not a GitHub organization name: bad org"),
            ("ddev\ncoder-ddev-com\na,b\n", "not a GitHub organization name: a,b"),
            ("ddev\ncoder-ddev-com\nDDEV\n", "listed more than once"),
            ("404: Not Found\n", "not a GitHub organization name"),
        ]:
            with self.subTest(orgs=orgs):
                result = self.run_script(orgs)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stderr)
                self.assertFalse(self.env_file.exists())
        self.assertEqual(self.restarts(), 0)

    def test_restores_the_old_list_if_coder_does_not_start(self):
        self.assertEqual(self.run_script("ddev\ncoder-ddev-com\ngood\n").returncode, 0)
        before = self.env_file.read_text()
        result = self.run_script("ddev\ncoder-ddev-com\nbroken\n")
        self.assertEqual(result.returncode, 1)
        self.assertIn("Putting the old one back", result.stderr)
        self.assertEqual(self.env_file.read_text(), before)

    def test_first_run_that_fails_keeps_coder_env(self):
        result = self.run_script("ddev\ncoder-ddev-com\nbroken\n")
        self.assertEqual(result.returncode, 1)
        self.assertNotIn(VAR, self.env_file.read_text())

    def test_stops_without_the_service_drop_in(self):
        (self.dir / "no-dropin").touch()
        result = self.run_script("ddev\ncoder-ddev-com\n")
        self.assertEqual(result.returncode, 1)
        self.assertIn("does not read", result.stderr)
        self.assertFalse(self.env_file.exists())


if __name__ == "__main__":
    unittest.main()
