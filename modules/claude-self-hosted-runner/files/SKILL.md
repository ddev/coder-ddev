---
name: coder-shared-workspace
description: Rules for sharing this Coder workspace, its Docker daemon and its DDEV install with other Claude sessions that the self-hosted runner runs at the same time. Read before running ddev, docker, or a repository's integration tests, before cleaning up disk, and before working in a checkout another session may be using.
---

# Sharing this workspace with other sessions

This workspace runs a Claude Code self-hosted runner that can host several
sessions at once. They all run as the same Unix user, with the same home
directory, one Docker daemon and one DDEV global configuration. Nothing
isolates them except the rules below.

## See who else is here

```bash
pgrep -af -- '--sdk-url' | grep -o 'sessions/cse_[A-Za-z0-9]*' | sort -u
pgrep -af -- '--sdk-url' | grep -o -- '--add-dir [^ ]*' | sort | uniq -c
```

The first lists active sessions; the second shows which directories they
work in. If you are the only session, the rest of this file still applies,
since another session can start at any time.

## Repositories and checkouts

- Each runner clones into its own directory, `~/workspace/runner-<n>/`, so
  no other session uses your checkout while you work. Never change files,
  branches or git state under another runner's directory.
- A runner keeps its checkouts from one session to the next. After every
  session, `claude-runner-sweep` cleans them: it stashes uncommitted changes
  and keeps each stash under `refs/runner-rescue/` (list them with
  `git for-each-ref refs/runner-rescue`), removes worktrees, and moves other
  clones to `~/.local/state/claude-runner-rescue/`. See "Leave the checkout
  clean" below.
- Work in the checkout the runner gave you. Do not make a new clone, and
  never make a worktree or clone to get around files an earlier session
  left behind. If a task needs a second checkout, ask the user first.
- Put scratch files in `~/tmp/<your session id>/`, not directly in `~/tmp`.

## Leave the checkout clean

When a session starts in a checkout that is not clean, a hook prints the
changed paths. Untracked files left by another branch can break a build or
change what it generates, such as DDEV's image tags.

- If the hook reports leftovers, they are not yours. Save them, then carry
  on in the same checkout:
  `git stash push --include-untracked -m "leftovers from an earlier session" && git update-ref "refs/runner-rescue/$(date -u +%Y%m%d-%H%M%S)-leftovers" refs/stash`.
  The ref keeps the stash after the runner clears the stash list.
  Do not commit, delete or restore them.
- The runner ends your session without warning after 30 minutes with no
  message from the user and no background task running, and after 48 hours
  in any case, which also stops background tasks. Before you finish a turn
  and wait for the user, commit your work, and push it if the task includes
  pushing. Make long jobs, such as test suites, resumable. What you
  leave uncommitted is stashed when the session ends, and a resumed session
  may run on another runner, in a checkout without it.
- If the hook says this session was released earlier and its changes were
  saved, tell the user what was saved before restoring any of it.
- At the end, delete the branches, worktrees and stashes you created, and
  leave `git status` clean.

## Tools and permission denials

`go`, `make`, `golangci-lint` and the other Homebrew tools are on PATH in
every shell. A login shell is not needed. When a command fails with
"Permission ... has been denied", a permission rule blocked it. The tool is
not missing. Read the repository's `AGENTS.md` and `.claude/settings.json`
for the command to use instead, such as `make` in place of `go build`.

## Docker and DDEV

There is one Docker daemon. A command that affects every container affects
every session.

- **Never** run these unless the user asks for them:
  `ddev poweroff`, `ddev stop --all`, `ddev delete images`,
  `ddev clean`, `docker system prune`, `docker volume prune`,
  `docker rm -f $(docker ps -aq)`, or anything that restarts dockerd.
  Stop, restart or delete only projects you started. A hook asks the user
  before most of these run; when it does, say why you need it.
- Your session already has its own DDEV global directory: the runner sets
  [`DDEV_XDG_CONFIG_HOME`](https://docs.ddev.com/en/stable/users/usage/architecture/#global-files)
  to `~/.claude-runner/ddev-config/runner-<n>`, and resets it from
  `~/.ddev` before every session. Your project list and global settings
  are yours, and a `ddev config global` you run lasts only for this
  session. Don't unset or change the variable, and don't point it at
  `~/.ddev`. Keep the router settings unchanged: the router and
  `ddev-ssh-agent` containers are shared by every session. Never edit or
  delete `~/.ddev` itself, even if DDEV warns that it is unused; it is the
  workspace owner's.
- Project names are still global, because Docker container names are.
  Give throwaway projects names no other session will pick, such as
  `<purpose>-<first 8 characters of your session id>`, and delete them with
  `ddev delete -Oy <name>` when done. The names registered in the workspace
  (`$CODER_PROJECT_NAMES`) are the only ones reachable from a browser. Each
  session's `ddev list` shows only its own projects, so list every running
  one with `docker ps --format '{{.Label "com.ddev.site-name"}}' | grep . | sort -u`,
  and ask before taking a name another session is using.
- Do not set fixed host ports (`host_https_port`, `host_webserver_port`,
  `host_db_port`) in a project. Let DDEV choose, so two projects never
  collide. Pick free ports for any other server you run.
- A project you started may be stopped by another session's tests (see
  below). If it is, `ddev start` it again.

## Tests that take over Docker

Some test suites start and power off DDEV projects on their own, for
example the integration tests of `ddev/ddev` (`make testpkg`, `make testcmd`,
`go test ./pkg/ddevapp/...`), which run `ddev poweroff`. Run those only
while holding the workspace-wide Docker lock, so two of them never run at
the same time. It's the same lock that `/ddev:review` and `/ddev:ci-failure`
take. The label names the repository and your task, such as
`test-ddev-20261219_rfay_fix_networking`:

```bash
ddev-docker-lock acquire test-<repo>-<task>   # run it in the background
make testpkg TESTARGS="-run TestName"
ddev-docker-lock release test-<repo>-<task>
```

`acquire` returns once the lock is yours. If it prints `waiting for`, tell
the user which label holds the lock, rather than waiting silently. Release
the lock as soon as the Docker work is done, even when it failed; a lock
that is never released expires after 3 hours. Code that only compiles or
runs unit tests that do not touch Docker needs no lock.

## Disk

The disk is shared. When it fills up, stop what you started and delete
only what you created (build output, your worktrees, your `~/tmp`
directory, your test projects). Never delete another session's files, and
never prune Docker images or volumes another session may use.

## GitHub and `gh`

HTTPS git (the clone, fetch, and pushes to `origin`) and the GitHub MCP
tools act as the GitHub account connected to the claude.ai account that
started this session, through Anthropic's proxy. The MCP tools reach only
the repositories attached to the session.

`gh` here is the workspace's own `gh`, and acts as whoever logged it in,
normally the workspace owner.

- Run `gh auth status`. With a login, `gh` works fully, GraphQL included,
  for every repository that account can reach. Use it when the user's
  instructions say to.
- Without a login, use the GitHub MCP tools. Don't report the missing
  login as a problem, and don't run `gh auth login` or set `GH_TOKEN`
  yourself; that is the user's decision.

## Pushing over SSH

`SSH_AUTH_SOCK` points at the workspace SSH agent relay,
`~/.ssh-agent-relay/agent.sock`. The relay uses the workspace owner's own
agent when one is forwarded (VS Code, `coder ssh -A`). Otherwise it uses
the owner's Coder key, which GitHub accepts once the owner adds it to
their account (`coder publickey` prints it). SSH pushes act as the
workspace owner, who may not be the person who started this session.

- When you add a remote, such as the user's fork, use its SSH URL:
  `git remote add <name> git@github.com:<owner>/<repo>`. HTTPS pushes go
  through the session's git proxy, which reaches only the repositories
  attached to the session.
- Leave `origin` as the runner cloned it.
- `ssh -T git@github.com` greets the account SSH pushes act as. Compare it
  with the account the MCP tools report (`get_me`), or with
  `gh api user --jq .login` when `gh` has a login. If they differ, or you
  have neither to compare, ask the user before pushing over SSH.
- On `Permission denied (publickey)`, ask the user to forward an agent or
  add the Coder key to GitHub. Never create, copy or print keys.

## Make each push easy to approve

The user approves a push by reading its command, often on a phone. Keep
every check above in its own command, before the push, and make the push
look like what the user would type:

- Add a missing remote alone, never in the same command as a push.
- Push with one plain command naming the remote and branch:
  `git push -u <remote> <branch>` the first time, then
  `git push <remote> <branch>`, or
  `git push --force-with-lease <remote> <branch>` after a rebase or amend.
  Don't use `&&`, `;`, pipes, loops, `sleep`, variables, subshells or
  `bash -c`. If the shell isn't in the checkout, use `git -C <path>`.
- Right before the push, say which branch is going to which remote URL,
  which commits it carries (from a separate `git log --oneline`), and
  whether it rewrites the branch and why.
- On a network error, report it and run the same command again as a new
  call. Never write a retry loop.
- A repository's own `AGENTS.md` or `CLAUDE.md` may say more, for example
  which forms its `ask` rule matches. Follow it where it is stricter.
