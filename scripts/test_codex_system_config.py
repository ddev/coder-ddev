"""Exercise the workspace configuration helper without sudo or a live workspace."""
from pathlib import Path
import subprocess
import tempfile
import tomllib
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "freeform/codex-system-config.sh"


class CodexSystemConfigTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.directory = Path(self.temporary.name) / "etc-codex"
        self.config = self.directory / "config.toml"

    def run_helper(self, enabled, succeeds=True):
        result = subprocess.run(
            ["bash", str(SCRIPT), str(enabled).lower(), str(self.directory)],
            capture_output=True, text=True,
        )
        self.assertEqual(result.returncode == 0, succeeds, result.stderr)
        return result

    def test_default_off_does_not_create_config(self):
        self.run_helper(False)
        self.assertFalse(self.directory.exists())

    def test_opt_in_is_idempotent_and_off_removes_owned_defaults(self):
        self.run_helper(True)
        first = self.config.read_bytes()
        self.assertEqual(tomllib.loads(first.decode()), {
            "default_permissions": ":danger-full-access", "approval_policy": "never",
        })
        self.assertEqual(self.config.stat().st_mode & 0o777, 0o644)
        self.run_helper(True)
        self.assertEqual(first, self.config.read_bytes())
        self.run_helper(False)
        self.assertFalse(self.config.exists())

    def test_independent_configuration_is_preserved(self):
        self.directory.mkdir()
        original = 'model = "custom-model"\n'
        self.config.write_text(original)
        result = self.run_helper(True)
        self.assertIn("defaults were not applied", result.stderr)
        self.run_helper(False)
        self.assertEqual(self.config.read_text(), original)

    def test_modified_managed_configuration_is_preserved(self):
        self.run_helper(True)
        original = self.config.read_text() + 'model = "custom-model"\n'
        self.config.write_text(original)
        result = self.run_helper(True)
        self.assertIn("defaults were not applied", result.stderr)
        self.run_helper(False)
        self.assertEqual(self.config.read_text(), original)

    def test_symlink_is_not_followed(self):
        self.directory.mkdir()
        target = Path(self.temporary.name) / "user-config.toml"
        target.write_text('model = "custom-model"\n')
        self.config.symlink_to(target)
        result = self.run_helper(True)
        self.assertIn("defaults were not applied", result.stderr)
        self.run_helper(False)
        self.assertTrue(self.config.is_symlink())
        self.assertEqual(target.read_text(), 'model = "custom-model"\n')


if __name__ == "__main__":
    unittest.main()
