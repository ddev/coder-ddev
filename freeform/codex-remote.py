#!/usr/bin/env python3
"""Start Codex Remote and register this workspace; pair only on a user click."""
import argparse
import fcntl
import json
import os
import socket
import select
import signal
import time
import tempfile
from pathlib import Path
import subprocess
import sys
import uuid


class HistoryClient:
    """Use a private stdio server for history and an empty starter; never send a turn."""

    def __init__(self, directory):
        self.directory = directory

    def __enter__(self):
        self.process = subprocess.Popen(
            ["codex", "app-server", "--listen", "stdio://"], cwd=self.directory,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        )
        self.buffer = b""
        self.sequence = 0
        self.deadline = time.monotonic() + 15
        try:
            self.call("initialize", {"clientInfo": {"name": "ddev_freeform_history", "version": "1"}})
            self.send({"method": "initialized"})
        except Exception:
            self.__exit__(None, None, None)
            raise
        return self

    def send(self, message):
        self.process.stdin.write((json.dumps(message) + "\n").encode())
        self.process.stdin.flush()

    def call(self, method, params):
        self.sequence += 1
        self.send({"id": self.sequence, "method": method, "params": params})
        while True:
            if b"\n" not in self.buffer:
                remaining = self.deadline - time.monotonic()
                if remaining <= 0 or not select.select([self.process.stdout], [], [], remaining)[0]:
                    raise RpcError("History lookup timed out")
                chunk = os.read(self.process.stdout.fileno(), 65536)
                if not chunk:
                    raise RpcError("History connection closed")
                self.buffer += chunk
                continue
            line, self.buffer = self.buffer.split(b"\n", 1)
            message = json.loads(line)
            if message.get("id") != self.sequence or "method" in message:
                continue
            if "error" in message:
                raise RpcError("History lookup failed")
            return message["result"]

    def __exit__(self, *_):
        try:
            self.process.stdin.close()
        except BrokenPipeError:
            pass
        if self.process.poll() is None:
            self.process.terminate()
        try:
            self.process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
        self.process.stdout.close()


def has_saved_sessions(directory):
    with HistoryClient(directory) as client:
        result = client.call("thread/list", {"limit": 1, "archived": False, "currentAccountOnly": True})
        return bool(result["data"])


def launch(name, directory, workspace_id, skip_permissions):
    arguments = []
    try:
        if quiet_command("login", "status", directory=directory):
            if has_saved_sessions(directory):
                arguments = ["resume", "--all"]
            else:
                with HistoryClient(directory) as client:
                    thread_id = ensure_starter_chat(client, name, directory, workspace_id)
                    client.call("thread/read", {"threadId": thread_id, "includeTurns": False})
                arguments = ["resume", thread_id]
    except (RpcError, OSError, ValueError, KeyError, TypeError, subprocess.TimeoutExpired):
        print("Could not prepare saved chats. Opening Codex; use /resume to find earlier chats.", flush=True)
    command = ["codex", *arguments]
    if skip_permissions:
        command.append("--dangerously-bypass-approvals-and-sandbox")
    os.chdir(directory)
    os.execvp(command[0], command)


class RpcError(RuntimeError):
    pass


class Client:
    """Use WebSocket over the daemon's private Unix socket, with no TCP listener."""

    def __enter__(self):
        import websocket

        codex_directory = Path(os.environ.get("CODEX_HOME", str(Path.home() / ".codex")))
        path = codex_directory / "app-server-control/app-server-control.sock"
        connection = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        connection.settimeout(20)
        self.connection = None
        self.deadline = time.monotonic() + 60
        self.sequence = 0
        try:
            connection.connect(str(path))
            self.connection = websocket.create_connection(
                "ws://localhost/", socket=connection, timeout=20, suppress_origin=True,
            )
            self.call("initialize", {
                "clientInfo": {"name": "ddev_freeform_setup", "version": "1"},
                "capabilities": {"experimentalApi": True},
            })
            self.connection.send(json.dumps({"method": "initialized"}))
        except Exception as error:
            self.__exit__(None, None, None)
            connection.close()
            raise RpcError("Cannot connect to the Codex project service") from error
        return self

    def __exit__(self, *_):
        # Closing this client leaves the daemon and existing chats running.
        if self.connection is not None:
            try:
                self.connection.close(timeout=1)
            except OSError:
                pass

    def call(self, method, params):
        import websocket

        self.sequence += 1
        request_id = self.sequence
        try:
            self.connection.send(json.dumps({"id": request_id, "method": method, "params": params}))
        except websocket.WebSocketException as error:
            raise RpcError("Codex project request failed") from error
        while True:
            remaining = self.deadline - time.monotonic()
            if remaining <= 0:
                raise RpcError("Project setup timed out")
            self.connection.settimeout(min(20, remaining))
            try:
                raw = self.connection.recv()
            except websocket.WebSocketException as error:
                raise RpcError("Codex project connection failed") from error
            if not raw:
                raise RpcError("Codex project connection closed")
            message = json.loads(raw)
            if message.get("id") != request_id or "method" in message:
                continue
            if "error" in message:
                # Do not log full protocol responses or config contents.
                raise RpcError(f"{method} failed ({message['error'].get('code')})")
            return message["result"]


def ensure_project(client, name, directory, workspace_id):
    root = str(Path(directory).resolve(strict=True))
    cursor = None
    for _ in range(100):
        page = client.call("project/list", {"limit": 100, "cursor": cursor})
        for project in page["data"]:
            if any(item["path"] == root for item in project["roots"]):
                ensure_trust(client, root)
                return project, False
        cursor = page.get("nextCursor")
        if not cursor:
            break
    else:
        raise RpcError("Project list exceeded the setup limit")
    result = client.call("project/create", {
        "idempotencyKey": str(uuid.uuid5(uuid.NAMESPACE_URL, f"ddev-freeform:{workspace_id}:{root}")),
        "name": name, "roots": [{"path": root}],
    })
    ensure_trust(client, root)
    return result["project"], True


def ensure_trust(client, root):
    result = client.call("config/read", {"includeLayers": False, "cwd": root})
    existing = (result["config"].get("projects") or {}).get(root, {}).get("trust_level")
    if existing is None:
        client.call("config/value/write", {
            "keyPath": f"projects.{json.dumps(root)}.trust_level",
            "value": "trusted", "mergeStrategy": "upsert",
        })
    elif existing != "trusted":
        print("Existing folder trust choice retained. Confirm trust in Codex if prompted.")


def register(name, directory, workspace_id):
    with Client() as client:
        project, _ = ensure_project(client, name, directory, workspace_id)
        ensure_starter_chat(client, name, directory, workspace_id, project["id"])


def starter_state_path(directory, workspace_id):
    home = Path(os.environ.get("CODEX_HOME", str(Path.home() / ".codex")))
    key = uuid.uuid5(uuid.NAMESPACE_URL, f"ddev-freeform:{workspace_id}:{Path(directory).resolve()}")
    return home / "ddev-freeform" / f"{key}.json"


def write_starter_state(path, state):
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as file:
        temporary = Path(file.name)
        json.dump(state, file)
    try:
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)


def ensure_starter_chat(client, name, directory, workspace_id, project_id=None):
    path = starter_state_path(directory, workspace_id)
    path.parent.mkdir(parents=True, exist_ok=True)
    # Startup and the terminal button can overlap; keep one starter chat per workspace/root.
    with path.with_suffix(".lock").open("a") as lock:
        deadline = time.monotonic() + 5
        while True:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise RpcError("Starter setup is already running")
                time.sleep(0.1)
        state = json.loads(path.read_text()) if path.exists() else None
        if path.exists() and (
            not isinstance(state, dict)
            or not isinstance(state.get("threadId"), str)
            or not state["threadId"]
            or not isinstance(state.get("named"), bool)
        ):
            # Do not replace damaged state with a duplicate chat. The launcher
            # can still open normally and the user can recover through /resume.
            raise RpcError("Starter state is invalid")
        if state is None:
            params = {"cwd": directory, "ephemeral": False}
            if project_id is not None:
                params["projectId"] = project_id
            thread = client.call("thread/start", params)["thread"]
            state = {"threadId": thread["id"], "named": False}
            write_starter_state(path, state)
        elif state["named"]:
            # Startup must not recreate deleted chats or overwrite a user's title.
            return state["threadId"]
        else:
            thread = client.call("thread/read", {"threadId": state["threadId"], "includeTurns": False})["thread"]
        if not thread.get("name"):
            client.call("thread/name/set", {"threadId": state["threadId"], "name": name})
        state["named"] = True
        write_starter_state(path, state)
        return state["threadId"]


def quiet_command(*arguments, directory, show_errors=False):
    # stdout may carry pairing details, so it is never printed. With
    # show_errors, stderr is printed on failure so startup logs say why,
    # without the daemon's JSON progress lines.
    result = subprocess.run(
        ["codex", *arguments], cwd=directory, stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE if show_errors else subprocess.DEVNULL,
        text=True, timeout=45,
    )
    if result.returncode != 0 and show_errors and result.stderr:
        lines = [line for line in result.stderr.splitlines()
                 if line.strip() and not line.lstrip().startswith("{")]
        if lines:
            print("\n".join(lines), file=sys.stderr, flush=True)
    return result.returncode == 0


def use_workspace_ssh_agent():
    """Coder apps and startup scripts skip ~/.bashrc, which sets this in shells."""
    os.environ.setdefault("SSH_AUTH_SOCK", str(Path.home() / ".ssh-agent-relay/agent.sock"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["start", "pair", "launch"])
    parser.add_argument("name")
    parser.add_argument("directory")
    parser.add_argument("workspace_id")
    parser.add_argument("--skip-permissions", action="store_true")
    args = parser.parse_args()
    use_workspace_ssh_agent()
    if args.mode == "launch":
        return launch(args.name, args.directory, args.workspace_id, args.skip_permissions)
    if args.mode == "pair":
        try:
            result = connect(args)
        except KeyboardInterrupt:
            print("Connection setup cancelled. Reopen Connect Codex to try again.", flush=True)
            result = 1
        except Exception:
            # Report failure before holding the terminal open, without exposing
            # protocol responses or authentication details in a traceback.
            print("Connection setup failed unexpectedly. Reopen Connect Codex to retry, or use the Codex terminal button.", flush=True)
            result = 1
        wait_for_tab_close()
        return result
    return connect(args)


def wait_for_tab_close():
    print("\nClose this browser tab when finished.\nFor a fresh pairing code, reopen Connect Codex.", flush=True)
    # Exiting a Coder reconnecting terminal can rerun its command and issue a new code.
    signal.signal(signal.SIGINT, signal.SIG_IGN)
    while True:
        signal.pause()


def connect(args):
    # Startup must not fail the whole workspace while login is still pending.
    failure_status = 1 if args.mode == "pair" else 0
    if not Path(args.directory).is_dir():
        print(f"Project folder is not ready: {args.directory}. Reopen Connect Codex after setup finishes.")
        return failure_status
    try:
        if not quiet_command("login", "status", directory=args.directory):
            if args.mode == "start":
                print("Click Connect Codex on your Coder workspace page to sign in and connect your desktop app.")
                return 0
            while True:
                print("\nSign in to ChatGPT\n"
                      "Open the sign-in link in another tab and enter the sign-in code there.\n"
                      "Keep this tab open. Pairing follows here after sign-in.\n", flush=True)
                try:
                    subprocess.run(["codex", "login", "--device-auth"], cwd=args.directory, timeout=600)
                except subprocess.TimeoutExpired:
                    pass
                # A browser sign-in can finish just after the CLI returns.
                for attempt in range(4):
                    if attempt:
                        time.sleep(1)
                    if quiet_command("login", "status", directory=args.directory):
                        break
                else:
                    print("Sign-in did not finish. Check that device-code login is enabled\n"
                          "in your ChatGPT security settings or with your administrator.")
                    if not os.isatty(0):
                        return 1
                    try:
                        input("Press Enter to retry sign-in here, or Ctrl+C to cancel. ")
                    except EOFError:
                        return 1
                    continue
                break
        if not quiet_command("remote-control", "start", directory=args.directory, show_errors=True):
            print("Remote control could not start; the error is shown above.")
            return failure_status
    except (OSError, subprocess.TimeoutExpired):
        print("Codex setup did not finish. Wait for installation or sign-in to finish, then reopen Connect Codex.")
        return failure_status
    try:
        register(args.name, args.directory, args.workspace_id)
    except (RpcError, OSError, ImportError, ValueError, KeyError, TypeError):
        print(f"Workspace project or starter chat setup could not complete. Pairing can continue. Open Codex on the workspace page to start chatting in {args.directory}.")
    if args.mode == "pair":
        print(f"\nConnect Codex · {args.name}\n"
              "Signed in to ChatGPT\n\n"
              "Pair your desktop app\n"
              "1. Open the ChatGPT desktop app on your computer.\n"
              "2. Open Settings > Connections > Control other devices.\n"
              "3. Click Add and enter the pairing code shown below.\n", flush=True)
        # Pairing codes go only to this user-opened terminal, never startup logs.
        try:
            result = subprocess.run(["codex", "remote-control", "pair"], cwd=args.directory, timeout=45)
            if result.returncode == 0:
                print("\nOnce paired, start a chat either way.\n\n"
                      "Start a chat from the Coder workspace\n"
                      "1. On your Coder workspace page, click Codex.\n"
                      "2. Send your first message. To continue on desktop, open Recent.\n\n"
                      "Start a chat from the desktop app\n"
                      "1. Open a new chat. Above the message box, click the current\n"
                      "   environment (often This computer).\n"
                      "2. Choose Remote, then select your workspace. Look for Ready to use.\n"
                      "3. Click Choose project. The first time, choose New remote project\n"
                      f"   and select {args.directory}. The workspace name is a handy label.\n"
                      "   Next time, pick the project you saved.\n"
                      "4. Type and send your first message.\n\n"
                      "Organize your sidebar (optional)\n"
                      "Create a sidebar section, then drag your chat from Recent into it.")
            else:
                print("Could not generate a pairing code. Reopen Connect Codex to retry.")
            return result.returncode
        except (OSError, subprocess.TimeoutExpired):
            print("Pairing did not complete. Reopen Connect Codex to retry.")
            return 1
    print("Codex remote control started. Open Connect Codex when you need to connect a device.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
