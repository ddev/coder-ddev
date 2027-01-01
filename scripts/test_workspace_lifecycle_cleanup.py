"""Check what the idle-workspace janitor counts as use, with a fake coder CLI."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest


SCRIPT = Path(__file__).resolve().parent / "workspace-lifecycle-cleanup.sh"
DAY = 86400

FAKE_CODER = """#!/usr/bin/env bash
case "$1" in
  list) cat "$FAKE_DIR/workspaces.json" ;;
  users) echo '[{"username":"alice","name":"Alice","email":"alice@example.com"}]' ;;
  delete) echo "$2" >>"$FAKE_DIR/deleted" ;;
esac
"""
FAKE_CURL = """#!/usr/bin/env bash
echo "$@" >>"$FAKE_DIR/mail"
"""


def iso(epoch):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(epoch))


class JanitorTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.now = int(time.time())
        bin_dir = self.dir / "bin"
        bin_dir.mkdir()
        for name, body in (("coder", FAKE_CODER), ("curl", FAKE_CURL)):
            (bin_dir / name).write_text(body)
            (bin_dir / name).chmod(0o755)
        self.state_file = self.dir / "state.json"

    def session(self, age_days, name="ws", runner=1):
        path = self.dir / f"homes/alice-{name}/workspace/runner-{runner}/_sessions"
        path.mkdir(parents=True)
        when = self.now - age_days * DAY
        os.utime(path, (when, when))

    def run_janitor(self, *args, idle=10, notified=None, **env):
        """Run with one workspace; return (output, state, deleted names)."""
        (self.dir / "workspaces.json").write_text(json.dumps([{
            "id": "id-1", "name": "ws", "owner_name": "alice",
            "last_used_at": iso(self.now - idle * DAY),
        }]))
        state = {}
        if notified is not None:
            state["id-1"] = {"notified_at": iso(self.now - notified * DAY)}
        self.state_file.write_text(json.dumps(state))
        result = subprocess.run(
            ["bash", str(SCRIPT), "--force", *args],
            env={
                "PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}",
                "FAKE_DIR": str(self.dir), "STATE_FILE": str(self.state_file),
                "WORKSPACE_HOMES_DIR": str(self.dir / "homes"),
                "MAILGUN_API_KEY": "x", "MAILGUN_DOMAIN": "example.com",
                "DISCORD_RELAY_URL": "", **env,
            },
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        deleted = self.dir / "deleted"
        return (result.stdout, json.loads(self.state_file.read_text()),
                deleted.read_text().split() if deleted.exists() else [])

    def test_idle_workspace_is_notified(self):
        out, state, _ = self.run_janitor()
        self.assertIn("notified=1", out)
        self.assertIn("id-1", state)
        self.assertIn("alice@example.com", (self.dir / "mail").read_text())

    def test_recent_runner_session_counts_as_use(self):
        self.session(30, runner=1)
        self.session(1, runner=2)
        out, state, _ = self.run_janitor()
        self.assertIn("kept=1", out)
        self.assertEqual(state, {})

    def test_old_runner_session_does_not(self):
        self.session(9)
        out, _, _ = self.run_janitor(idle=20)
        self.assertIn("idle 9d", out)
        self.assertIn("notified=1", out)

    def test_future_session_time_is_ignored(self):
        self.session(-100)
        out, _, _ = self.run_janitor()
        self.assertIn("notified=1", out)

    def test_session_after_notice_cancels_deletion(self):
        self.session(2)
        out, state, deleted = self.run_janitor(idle=20, notified=8)
        self.assertIn("revived=1", out)
        self.assertEqual((state, deleted), ({}, []))

    def test_session_shortly_before_notice_cancels_deletion(self):
        self.session(9)
        out, state, deleted = self.run_janitor(idle=20, notified=8)
        self.assertIn("revived=1", out)
        self.assertEqual((state, deleted), ({}, []))

    def test_unused_after_notice_is_deleted(self):
        self.session(16)
        _, state, deleted = self.run_janitor(idle=20, notified=8)
        self.assertEqual((state, deleted), ({}, ["alice/ws"]))

    def test_excluded_workspace_is_kept_and_its_notice_dropped(self):
        out, state, deleted = self.run_janitor(
            idle=20, notified=8, EXCLUDE_WORKSPACES="bob/ws alice/ws")
        self.assertIn("pruned=1", out)
        self.assertEqual((state, deleted), ({}, []))

    def test_exclusion_needs_the_whole_name(self):
        _, _, deleted = self.run_janitor(
            idle=20, notified=8, EXCLUDE_WORKSPACES="alice/ws2 alice/w ws")
        self.assertEqual(deleted, ["alice/ws"])

    def test_purge_respects_sessions_and_exclusions(self):
        _, _, deleted = self.run_janitor(
            "--purge-idle-days=5", EXCLUDE_WORKSPACES="alice/ws")
        self.assertEqual(deleted, [])
        self.session(1)
        _, _, deleted = self.run_janitor("--purge-idle-days=5")
        self.assertEqual(deleted, [])

    def test_purge_deletes_idle(self):
        _, _, deleted = self.run_janitor("--purge-idle-days=5")
        self.assertEqual(deleted, ["alice/ws"])


if __name__ == "__main__":
    unittest.main()
