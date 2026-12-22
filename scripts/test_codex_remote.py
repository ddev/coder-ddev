"""Check pairing lifecycle and idempotent project/trust setup without a login."""
import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import select
import signal
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch, Mock


spec = importlib.util.spec_from_file_location(
    "codex_remote", Path(__file__).resolve().parents[1] / "freeform/codex-remote.py",
)
remote = importlib.util.module_from_spec(spec)
spec.loader.exec_module(remote)


class ProjectClient:
    def __init__(self, projects=None, trust=None):
        self.projects = projects or []
        self.trust = trust
        self.calls = []

    def call(self, method, params):
        self.calls.append((method, params))
        if method == "project/list":
            return {"data": self.projects}
        if method == "project/create":
            project = {"id": "project-id", "name": params["name"], "roots": params["roots"]}
            self.projects.append(project)
            return {"project": project}
        if method == "config/read":
            return {"config": {"projects": {params["cwd"]: {"trust_level": self.trust}}}}
        if method == "config/value/write":
            self.trust = params["value"]
            return {}
        raise AssertionError(method)


class ProjectTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = str(Path(self.temporary.name).resolve())

    def test_create_name_root_and_trust_then_reuse(self):
        client = ProjectClient()
        project, created = remote.ensure_project(client, "workspace-name", self.root, "workspace-id")
        self.assertTrue(created)
        self.assertEqual(project["name"], "workspace-name")
        self.assertEqual(project["roots"], [{"path": self.root}])
        self.assertEqual(client.trust, "trusted")
        reused, created = remote.ensure_project(client, "workspace-name", self.root, "workspace-id")
        self.assertFalse(created)
        self.assertEqual(reused["id"], project["id"])
        self.assertEqual(sum(m == "project/create" for m, _ in client.calls), 1)
        self.assertEqual(sum(m == "config/value/write" for m, _ in client.calls), 1)

    def test_existing_name_and_explicit_untrusted_choice_are_preserved(self):
        client = ProjectClient([{"id": "manual", "name": "My project", "roots": [{"path": self.root}]}], "untrusted")
        with contextlib.redirect_stdout(io.StringIO()):
            project, created = remote.ensure_project(client, "workspace-name", self.root, "workspace-id")
        self.assertFalse(created)
        self.assertEqual(project["name"], "My project")
        self.assertFalse(any(m in ("project/create", "config/value/write") for m, _ in client.calls))

    def test_registration_key_is_stable_across_retries(self):
        keys = []
        for _ in range(2):
            client = ProjectClient()
            remote.ensure_project(client, "workspace-name", self.root, "workspace-id")
            keys.extend(p["idempotencyKey"] for m, p in client.calls if m == "project/create")
        self.assertEqual(keys[0], keys[1])

    def test_reuse_project_on_later_page(self):
        client = ProjectClient()
        original_call = client.call
        def call(method, params):
            if method == "project/list":
                if params.get("cursor") is None:
                    return {"data": [], "nextCursor": "next"}
                return {"data": [{"id": "manual", "name": "Existing", "roots": [{"path": self.root}]}]}
            return original_call(method, params)
        client.call = call
        _, created = remote.ensure_project(client, "workspace-name", self.root, "workspace-id")
        self.assertFalse(created)


class LifecycleTests(unittest.TestCase):
    def test_cancelled_or_unexpected_pairing_failure_is_visible_before_waiting(self):
        for error, message in ((KeyboardInterrupt(), "cancelled"), (RuntimeError("private details"), "failed unexpectedly")):
            with self.subTest(error=type(error).__name__), \
                 patch("sys.argv", ["helper", "pair", "workspace", "/tmp", "id"]), \
                 patch.object(remote, "connect", side_effect=error), \
                 contextlib.redirect_stdout(io.StringIO()) as output:
                def wait():
                    self.assertIn(message, output.getvalue())
                    self.assertNotIn("private details", output.getvalue())
                with patch.object(remote, "wait_for_tab_close", side_effect=wait) as hold:
                    self.assertEqual(remote.main(), 1)
                hold.assert_called_once()

    def run_mode(self, mode, logged_in=True, project_error=None):
        with tempfile.TemporaryDirectory() as directory:
            with patch("sys.argv", ["codex-remote.py", mode, "workspace", directory, "workspace-id"]), \
                 patch.object(remote, "quiet_command", side_effect=[logged_in, True, True]) as quiet, \
                 patch.object(remote, "register", side_effect=project_error) as register, \
                 patch.object(remote, "wait_for_tab_close"), \
                 patch.object(remote.subprocess, "run", return_value=Mock(returncode=0)) as run, \
                 contextlib.redirect_stdout(io.StringIO()) as output:
                result = remote.main()
        return result, quiet, register, run, output.getvalue()

    def test_start_never_generates_pairing_code(self):
        result, quiet, register, run, _ = self.run_mode("start")
        self.assertEqual(result, 0)
        self.assertEqual(quiet.call_args_list[1].args, ("remote-control", "start"))
        register.assert_called_once()
        run.assert_not_called()

    def test_click_starts_and_pairs(self):
        result, quiet, register, run, _ = self.run_mode("pair")
        self.assertEqual(result, 0)
        self.assertEqual(quiet.call_args_list[1].args, ("remote-control", "start"))
        register.assert_called_once()
        run.assert_called_once()
        self.assertEqual(run.call_args.args[0], ["codex", "remote-control", "pair"])
        self.assertEqual(run.call_args.kwargs["timeout"], 45)

    def test_pending_login_defers_startup(self):
        result, quiet, register, run, output = self.run_mode("start", logged_in=False)
        self.assertEqual(result, 0)
        quiet.assert_called_once()
        self.assertEqual(quiet.call_args.args, ("login", "status"))
        register.assert_not_called()
        run.assert_not_called()
        self.assertIn("Click Connect Codex", output)

    def test_project_failure_does_not_prevent_pairing(self):
        result, _, _, run, output = self.run_mode("pair", project_error=remote.RpcError("unsupported"))
        self.assertEqual(result, 0)
        self.assertIn("Pairing can continue", output)
        run.assert_called_once()


    def test_click_signs_in_before_starting_and_pairing(self):
        result, quiet, register, run, output = self.run_mode("pair", logged_in=False)
        self.assertEqual(result, 0)
        self.assertEqual([call.args for call in quiet.call_args_list], [("login", "status"), ("login", "status"), ("remote-control", "start")])
        self.assertEqual([call.args[0] for call in run.call_args_list], [["codex", "login", "--device-auth"], ["codex", "remote-control", "pair"]])
        register.assert_called_once()
        self.assertIn("Keep this tab open", output)
        self.assertLess(output.index("Start a chat from the Coder workspace"), output.index("Start a chat from the desktop app"))

    def test_delayed_browser_sign_in_pairs_in_same_tab(self):
        with tempfile.TemporaryDirectory() as directory, \
             patch("sys.argv", ["helper", "pair", "workspace", directory, "id"]), \
             patch.object(remote, "quiet_command", side_effect=[False, False, True, True]), \
             patch.object(remote.time, "sleep") as pause, \
             patch.object(remote, "register"), patch.object(remote, "wait_for_tab_close"), \
             patch.object(remote.subprocess, "run", return_value=Mock(returncode=0)) as run, \
             contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(remote.main(), 0)
        pause.assert_called_once_with(1)
        self.assertEqual([call.args[0][1] for call in run.call_args_list], ["login", "remote-control"])

    def test_failed_login_does_not_start_remote_or_pair(self):
        with tempfile.TemporaryDirectory() as directory, \
             patch("sys.argv", ["helper", "pair", "workspace", directory, "id"]), \
             patch.object(remote.os, "isatty", return_value=False), \
             patch.object(remote.time, "sleep"), \
             patch.object(remote, "quiet_command", return_value=False) as quiet, \
             patch.object(remote, "register") as register, \
             patch.object(remote, "wait_for_tab_close"), \
             patch.object(remote.subprocess, "run", return_value=Mock(returncode=1)) as run, \
             contextlib.redirect_stdout(io.StringIO()) as output:
            self.assertEqual(remote.main(), 1)
        self.assertEqual(quiet.call_count, 5)
        register.assert_not_called()
        run.assert_called_once()
        self.assertIn("Sign-in did not finish", output.getvalue())


class SshAgentTests(unittest.TestCase):
    def test_every_mode_gives_codex_the_workspace_agent(self):
        relay = "/home/test/.ssh-agent-relay/agent.sock"
        for mode in ("start", "pair", "launch"):
            for environment, expected in (({}, relay), ({"SSH_AUTH_SOCK": "/other"}, "/other")):
                seen = []

                def record(*_):
                    seen.append(os.environ.get("SSH_AUTH_SOCK"))
                    return 0

                with self.subTest(mode=mode, environment=environment), \
                     patch("sys.argv", ["codex-remote.py", mode, "workspace", "/tmp", "workspace-id"]), \
                     patch.dict(os.environ, {"HOME": "/home/test", **environment}, clear=True), \
                     patch.object(remote, "launch", record), patch.object(remote, "connect", record), \
                     patch.object(remote, "wait_for_tab_close"):
                    self.assertEqual(remote.main(), 0)
                    self.assertEqual(seen, [expected])


class LauncherTests(unittest.TestCase):
    def test_history_controls_picker_and_permissions_for_both_paths(self):
        for saved in (False, True):
            for skip in (False, True):
                with self.subTest(saved=saved, skip=skip), \
                     patch.object(remote, "quiet_command", return_value=True), \
                     patch.object(remote, "has_saved_sessions", return_value=saved), \
                     patch.object(remote, "HistoryClient"), \
                     patch.object(remote, "ensure_starter_chat", return_value="starter-id"), \
                     patch.object(remote.os, "chdir"), patch.object(remote.os, "execvp") as execute:
                    remote.launch("workspace", "/home/coder", "workspace-id", skip)
                expected = ["codex", "resume", "--all" if saved else "starter-id"] + (["--dangerously-bypass-approvals-and-sandbox"] if skip else [])
                execute.assert_called_once_with("codex", expected)

    def test_first_login_skips_history_and_opens_codex(self):
        with patch.object(remote, "quiet_command", return_value=False), \
             patch.object(remote, "has_saved_sessions") as history, \
             patch.object(remote.os, "chdir"), patch.object(remote.os, "execvp") as execute:
            remote.launch("workspace", "/home/coder", "workspace-id", False)
        history.assert_not_called()
        execute.assert_called_once_with("codex", ["codex"])

    def test_history_failure_still_opens_codex(self):
        with patch.object(remote, "quiet_command", return_value=True), \
             patch.object(remote, "has_saved_sessions", side_effect=remote.RpcError("unavailable")), \
             patch.object(remote.os, "chdir"), patch.object(remote.os, "execvp") as execute, \
             contextlib.redirect_stdout(io.StringIO()) as output:
            remote.launch("workspace", "/home/coder", "workspace-id", False)
        execute.assert_called_once_with("codex", ["codex"])
        self.assertIn("/resume", output.getvalue())

    def test_history_includes_other_folders_for_current_account(self):
        with patch.object(remote, "HistoryClient") as factory:
            client = factory.return_value.__enter__.return_value
            client.call.return_value = {"data": []}
            self.assertFalse(remote.has_saved_sessions("/home/coder"))
            client.call.assert_called_once_with("thread/list", {"limit": 1, "archived": False, "currentAccountOnly": True})
            client.call.return_value = {"data": [{"id": "saved", "cwd": "/home/coder/Documents/Codex/chat"}]}
            self.assertTrue(remote.has_saved_sessions("/home/coder"))


class StarterTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.environment = patch.dict(remote.os.environ, {"CODEX_HOME": self.temporary.name})
        self.environment.start()
        self.addCleanup(self.environment.stop)
        self.client = Mock()
        self.thread = {"id": "starter-id", "name": None, "cwd": "/home/coder"}
        def call(method, params):
            if method in ("thread/start", "thread/read"):
                return {"thread": self.thread.copy()}
            if method == "thread/name/set":
                self.thread["name"] = params["name"]
                return {}
            raise AssertionError("Unexpected API method: " + method)
        self.client.call.side_effect = call

    def prepare(self, directory="/home/coder"):
        return remote.ensure_starter_chat(self.client, "workspace", directory, "workspace-id", "project-id")

    def test_one_named_empty_chat_across_repeated_setup(self):
        self.assertEqual(self.prepare(), "starter-id")
        self.assertEqual(self.prepare(), "starter-id")
        self.assertEqual([c.args[0] for c in self.client.call.call_args_list], ["thread/start", "thread/name/set"])
        self.assertEqual(self.client.call.call_args_list[0].args[1], {"cwd": "/home/coder", "ephemeral": False, "projectId": "project-id"})
        self.assertEqual(self.thread["name"], "workspace")

    def test_user_rename_and_deleted_chat_are_not_recreated_on_setup(self):
        self.prepare()
        self.thread["name"] = "My renamed chat"
        self.client.call.reset_mock()
        self.client.call.side_effect = remote.RpcError("deleted")
        self.assertEqual(self.prepare(), "starter-id")
        self.client.call.assert_not_called()
        self.assertEqual(self.thread["name"], "My renamed chat")

    def test_failed_name_retries_existing_chat_without_duplicate(self):
        original = self.client.call.side_effect
        def fail_name(method, params):
            if method == "thread/name/set":
                raise remote.RpcError("retry")
            return original(method, params)
        self.client.call.side_effect = fail_name
        with self.assertRaises(remote.RpcError):
            self.prepare()
        self.client.call.side_effect = original
        self.prepare()
        self.assertEqual(sum(c.args[0] == "thread/start" for c in self.client.call.call_args_list), 1)
        self.assertEqual(self.thread["name"], "workspace")

    def test_retry_preserves_name_set_by_user(self):
        path = remote.starter_state_path("/home/coder", "workspace-id")
        path.parent.mkdir(parents=True)
        remote.write_starter_state(path, {"threadId": "starter-id", "named": False})
        self.thread["name"] = "User title"
        self.prepare()
        self.assertEqual([c.args[0] for c in self.client.call.call_args_list], ["thread/read"])

    def test_different_roots_have_separate_starters(self):
        self.prepare()
        self.prepare("/home/coder/site")
        self.assertEqual(sum(c.args[0] == "thread/start" for c in self.client.call.call_args_list), 2)

    def test_damaged_state_is_preserved_without_creating_a_duplicate(self):
        path = remote.starter_state_path("/home/coder", "workspace-id")
        path.parent.mkdir(parents=True)
        for state in (None, [], {"threadId": [], "named": True}, {"threadId": "", "named": True}, {"threadId": "starter-id", "named": "false"}):
            with self.subTest(state=state):
                original = json.dumps(state)
                path.write_text(original)
                with self.assertRaises(remote.RpcError):
                    self.prepare()
                self.assertEqual(path.read_text(), original)
        self.client.call.assert_not_called()

    def test_busy_lock_times_out_without_touching_history(self):
        path = remote.starter_state_path("/home/coder", "workspace-id")
        path.parent.mkdir(parents=True)
        with path.with_suffix(".lock").open("a") as lock:
            remote.fcntl.flock(lock, remote.fcntl.LOCK_EX)
            with patch.object(remote.time, "monotonic", side_effect=[0, 6]):
                with self.assertRaisesRegex(remote.RpcError, "already running"):
                    self.prepare()
        self.client.call.assert_not_called()

    def test_deleted_starter_falls_back_to_new_chat_without_replacing_state(self):
        self.prepare()
        path = remote.starter_state_path("/home/coder", "workspace-id")
        original = path.read_bytes()
        with patch.object(remote, "quiet_command", return_value=True), \
             patch.object(remote, "has_saved_sessions", return_value=False), \
             patch.object(remote, "HistoryClient") as factory, \
             patch.object(remote.os, "chdir"), patch.object(remote.os, "execvp") as execute, \
             contextlib.redirect_stdout(io.StringIO()):
            factory.return_value.__enter__.return_value.call.side_effect = remote.RpcError("deleted")
            remote.launch("workspace", "/home/coder", "workspace-id", False)
        execute.assert_called_once_with("codex", ["codex"])
        self.assertEqual(path.read_bytes(), original)


class CompletionTests(unittest.TestCase):
    def test_enter_and_interrupt_do_not_exit_or_repeat_pairing(self):
        for status in (0, 1):
            with self.subTest(status=status):
                code = f"""
import importlib.util, sys
spec = importlib.util.spec_from_file_location('helper', {str(Path(remote.__file__).resolve())!r})
helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helper)
def connect(args):
    print('PAIR_ATTEMPT', flush=True)
    return {status}
helper.connect = connect
sys.argv = ['helper', 'pair', 'workspace', '/tmp', 'workspace-id']
helper.main()
"""
                process = subprocess.Popen([sys.executable, '-u', '-c', code], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                output = b""
                try:
                    while b"Close this browser tab" not in output:
                        self.assertTrue(select.select([process.stdout], [], [], 5)[0], 'Completion screen did not appear')
                        chunk = os.read(process.stdout.fileno(), 65536)
                        self.assertTrue(chunk, 'Pairing command exited')
                        output += chunk
                    process.stdin.write(b"\n\n")
                    process.stdin.flush()
                    with self.assertRaises(subprocess.TimeoutExpired):
                        process.wait(timeout=0.1)
                    process.send_signal(signal.SIGINT)
                    with self.assertRaises(subprocess.TimeoutExpired):
                        process.wait(timeout=0.1)
                finally:
                    process.terminate()
                    tail, errors = process.communicate(timeout=5)
                self.assertEqual((output + tail).count(b'PAIR_ATTEMPT'), 1)
                self.assertEqual(errors, b'')


class QuietCommandTests(unittest.TestCase):
    def run_quiet(self, returncode, show_errors):
        completed = subprocess.CompletedProcess([], returncode, stdout=None, stderr="websocket refused\n")
        errors = io.StringIO()
        with patch.object(remote.subprocess, "run", return_value=completed) as run, \
             contextlib.redirect_stderr(errors):
            result = remote.quiet_command("remote-control", "start", directory="/tmp", show_errors=show_errors)
        return result, errors.getvalue(), run.call_args.kwargs

    def test_failure_prints_stderr_when_requested(self):
        result, errors, kwargs = self.run_quiet(1, True)
        self.assertFalse(result)
        self.assertEqual(errors, "websocket refused\n")
        self.assertEqual(kwargs["stdout"], subprocess.DEVNULL)

    def test_failure_drops_json_progress_lines(self):
        stderr = ('Installing daemon\n'
                  '{"stage":"process_spawn","outcome":"succeeded"}\n'
                  '{"event":"process_spawned"}\n'
                  'Error: the connection is errored.\n')
        completed = subprocess.CompletedProcess([], 1, stdout=None, stderr=stderr)
        errors = io.StringIO()
        with patch.object(remote.subprocess, "run", return_value=completed), \
             contextlib.redirect_stderr(errors):
            self.assertFalse(remote.quiet_command("remote-control", "start", directory="/tmp", show_errors=True))
        self.assertEqual(errors.getvalue(), "Installing daemon\nError: the connection is errored.\n")

    def test_success_and_default_stay_quiet(self):
        self.assertEqual(self.run_quiet(0, True)[:2], (True, ""))
        result, errors, kwargs = self.run_quiet(1, False)
        self.assertEqual((result, errors), (False, ""))
        self.assertEqual(kwargs["stderr"], subprocess.DEVNULL)


if __name__ == "__main__":
    unittest.main()
