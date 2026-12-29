# Claude Code

Every workspace has [Claude Code](https://claude.com/claude-code) installed, and Claude can use everything in the workspace: DDEV, Docker, Git, Composer and the rest. You can use it in four ways:

| Way                                                          | Where you talk to Claude                         | Setup                                         |
| ------------------------------------------------------------ | ------------------------------------------------ | --------------------------------------------- |
| [In a terminal](#in-a-terminal)                              | A terminal in VS Code for Web, or over SSH       | None                                          |
| [VS Code extension](#in-vs-code)                             | A panel in VS Code for Web or desktop VS Code    | Install the extension once                    |
| [Remote control](#claude-code-remote-control)                | claude.ai/code or the Claude mobile app          | Turn on a workspace setting                   |
| [Self-hosted runner](#claude-code-self-hosted-runner)        | Sessions you start on claude.ai/code             | Turn on a workspace setting, save a secret    |

All of them use the same installation and the same login, both kept in your home directory, so they survive restarts.

## Logging in

The first time you run Claude Code, it asks how to log in:

1. Run `claude` in a terminal and choose to log in with your Claude account.
2. Claude Code prints a link. Open it in your browser, approve the login, and copy the code it shows.
3. Paste the code back into the terminal.

Claude Code works with a Claude Pro, Max, Team or Enterprise subscription, or with an Anthropic API key (set `ANTHROPIC_API_KEY`, for example in `~/.bashrc`). Remote control needs a subscription; API keys don't work for it.

## In a terminal

Open a terminal in the project directory (in VS Code for Web, **Terminal → New Terminal**) and start Claude:

```bash
cd ~/my-site
claude
```

Useful options:

```bash
claude --continue    # continue the last conversation here
claude --resume      # pick an earlier conversation

# one-off question: prints the answer and exits
claude -p "why does ddev start fail?"
```

!!! tip "Keep Claude running when you close the browser"
    A terminal in VS Code for Web ends when you close the tab, and so does a Claude session running in it. Start Claude inside `tmux` to keep it running, and reattach later from any terminal or SSH session:

    ```bash
    tmux new -s claude      # run claude in here; Ctrl-b d detaches
    tmux attach -t claude   # reattach later
    ```

    Or turn on [remote control](#claude-code-remote-control), which does this for you.

From your own computer, you can run Claude in the workspace over SSH with `coder ssh my-site`, then `cd` to the project and run `claude`. See [Using the Coder CLI](coder-cli.md).

## In VS Code

The [Claude Code extension](https://marketplace.visualstudio.com/items?itemName=anthropic.claude-code) adds a Claude panel to VS Code, with inline diffs of Claude's proposed changes.

**In VS Code for Web:**

1. Open the Extensions view (++ctrl+shift+x++, or ++cmd+shift+x++ on macOS).
2. Search for **Claude Code** and install the one published by **Anthropic**.
3. Open it with the Claude icon in the editor toolbar or the activity bar, or run **Claude Code: Open** from the Command Palette (++ctrl+shift+p++).

The extension is installed in the workspace, so it stays installed across restarts.

**In desktop VS Code:** connect to the workspace with the [Coder extension](https://marketplace.visualstudio.com/items?itemName=coder.coder-remote) (or `coder open vscode my-site`), then install the Claude Code extension in that remote window. VS Code installs it in the workspace, and Claude runs there, next to DDEV, rather than on your computer.

If you have already logged in from a terminal, the extension uses the same login. See Anthropic's [VS Code documentation](https://code.claude.com/docs/en/vs-code) for everything the extension can do.

## Tips for working with DDEV

- **Tell Claude the project uses DDEV.** Put a `CLAUDE.md` (or `AGENTS.md`) in the project saying to run PHP, Composer, Drush and tests through DDEV, for example `ddev composer install`, `ddev drush cr`, `ddev exec vendor/bin/phpunit`. Otherwise Claude may try to run them directly in the workspace, where the project's PHP version and extensions aren't installed.
- **Let Claude check the site from inside the workspace.** Claude can test its work with `curl`. Inside the workspace, the project's `https://<project>.ddev.site` URL reaches the site directly; the `coder.ddev.com` URLs need your browser login, so Claude can't use them. If `curl` rejects the certificate, run `mkcert -install` once.
- **Projects share one Docker daemon.** `ddev poweroff`, `ddev stop --all` or `docker system prune` affect every project in the workspace. Say so in `CLAUDE.md` if you run several projects.
- **Go code.** The workspace registers [gopls](https://go.dev/gopls/features/mcp) as an MCP server for Claude Code the first time it starts. Claude can then find a Go function's callers, check diagnostics and read package APIs through it. Run `claude mcp list` to see it. To remove it, run `claude mcp remove gopls -s user`; the workspace doesn't add it back.
- **Permission prompts.** By default Claude asks before running commands or editing files. You can allow specific commands as you go. Skipping prompts entirely (`--dangerously-skip-permissions`) lets Claude run anything in the workspace, including deleting databases.

## Keeping Claude Code up to date

Claude Code is installed with Homebrew, which persists across restarts:

```bash
brew upgrade claude-code@latest
claude --version
```

The VS Code extension updates itself from the Marketplace.

The [self-hosted runner](#claude-code-self-hosted-runner) needs no restart after an upgrade. Within a minute, each idle runner stops and starts again on the new version. A runner with a session running switches when the session ends.

## Claude Code remote control

Turn on **Enable Claude Code remote control** in the workspace's settings (all templates offer it) to drive Claude Code in the workspace from [claude.ai/code](https://claude.ai/code) or the Claude mobile app, even when no browser tab or terminal is open.

1. Turn the setting on when creating the workspace, or later in **Settings → Parameters**, then restart.
2. **First use:** click the **Claude Code** app button on the workspace page (or SSH in and run `tmux attach -t <workspace>`) and complete the one-time login and the workspace trust prompt.
3. The session then shows up on claude.ai/code under the workspace's name.

Claude runs in the `tmux` session named after the workspace, starting in your home directory. To work in a particular project, `cd` into it in any terminal and run `claude-here`. That starts a new remote-control session in that directory, named `<workspace>-<directory>`, and the previous session stops appearing in claude.ai/code.

- **Claude Code: skip permission prompts** runs Claude with `--dangerously-skip-permissions`. Only use it if you're comfortable with Claude running any command in the workspace without asking.
- Requires a Claude Pro, Max, Team or Enterprise subscription. API keys, Bedrock, Vertex and custom gateways are not supported.
- Remote sessions disconnect after about 10 minutes offline. The workspace restarts Claude when it starts, or when you click the **Claude Code** app button.

## Claude Code self-hosted runner

**Freeform only.** Turn on **Run a Claude Code self-hosted runner** to make the workspace a self-hosted environment for Claude Code on the web. Sessions you start on claude.ai/code in that environment then run in this workspace, with its Docker and DDEV.

One-time setup:

1. On claude.ai, create a self-hosted environment and copy its environment secret.
2. In the workspace, save it in `~/.claude-runner`, which the workspace creates when the setting is on. The `README.md` there has these steps, and says where the runner keeps its logs, checkouts and rescued work.

    ```bash
    # paste the secret, press Enter, then Ctrl-D
    cat > ~/.claude-runner/environment-secret
    chmod 600 ~/.claude-runner/environment-secret
    ```

3. Restart the workspace.

On every start, the runner runs in the `tmux` session `claude-runner` (`tmux attach -t claude-runner`), logging to `/tmp/claude-runner-<n>.log`. Sessions clone their repositories under `~/workspace/runner-<n>`. Run `claude-sessions` to list live sessions with their checkout, branch and number of unpushed commits.

- **Use a workspace only for the runner.** The runner rewrites `~/.gitconfig` and `~/.config/git` before every session. It can't be turned on together with remote control.
- **Concurrent sessions** (1 to 4) sets how many sessions run at once. They share the workspace's Docker daemon and DDEV, and a skill installed in `~/.claude/skills/coder-shared-workspace` tells them how to stay out of each other's way. Each runner's sessions get their own DDEV global directory (`DDEV_XDG_CONFIG_HOME`, under `~/.claude-runner/ddev-config/`), reset from your `~/.ddev` before every session, so they don't share a project list or global settings with each other or with you. A hook asks you before a session runs a command that affects every container, such as `ddev poweroff`, `ddev stop --all` or `docker system prune`. Integration tests that power off DDEV, such as `ddev/ddev`'s, still run one at a time. They wait for the same lock as [DDEV's agent skills](https://github.com/ddev/agent-skills) (`/ddev:commit`, `/ddev:review`, `/ddev:ci-failure`), which the workspace installs and updates in `~/.claude` each time it starts. For full isolation, and tests that run in parallel, use several workspaces with one session each; the same environment secret works in all of them (see [Who can use the runner](#who-can-use-the-runner)).
- **Checkouts are cleaned between sessions.** A runner keeps its clones under `~/workspace/runner-<n>`. When a session ends, including when the runner releases it after 30 idle minutes, or after 48 hours even while it is working, `claude-runner-sweep` cleans that runner's directory, and it runs again before each runner start. Uncommitted changes become `runner-rescue` stashes in the clone. The runner clears the stash list between sessions, so each rescue also gets a ref: list them with `git for-each-ref refs/runner-rescue` and restore one with `git stash apply <ref>`. Worktrees are removed. Extra clones a session made are deleted if everything in them is pushed, and otherwise moved to `~/.local/state/claude-runner-rescue/`. Everything the sweep does is logged in `~/.local/state/claude-runner-rescue/log`, and rescues are kept for 30 days. If a checkout is still dirty when a session starts, a hook tells Claude to stash the leftovers rather than work around them.
- **Commits name the person who started the session**, not Claude. A SessionStart hook looks up the GitHub account connected to their claude.ai account, the one the session's HTTPS pushes act as, and uses its profile name and its public email, or its `users.noreply.github.com` address when the email is private. If the lookup fails, commits are `Claude <noreply@anthropic.com>`. Commits are not signed: where a repository requires signed commits, re-sign the branch on your own computer with `git rebase --exec 'git commit --amend --no-edit -n -S' origin/main` and force-push.
- **Pushing to your fork.** Runner and remote-control sessions use the workspace SSH agent: your own agent when you have one forwarded (VS Code, `coder ssh -A`), otherwise your Coder key. Add your fork as an SSH remote, such as `git@github.com:<you>/<repo>`. If you don't forward an agent, add the key that `coder publickey` prints to your GitHub account. The runner adds GitHub's host keys to `~/.ssh/known_hosts`. SSH pushes act as the workspace owner, whoever started the session; see [Who acts on GitHub](#who-acts-on-github).

### Who acts on GitHub

The runner uses Anthropic-managed git. A session reaches GitHub in four ways. Two of them act as the account that started the session, and two act as you, the workspace owner:

| Path | Acts as |
|---|---|
| HTTPS git: the clone, fetch, and pushes to `origin` | The GitHub account connected to the claude.ai account that started the session |
| The GitHub MCP tools in a session | The same connected account, through Anthropic's proxy |
| `gh` | Whoever is logged in to `gh` in the workspace: you, after `gh auth login`. Without a login, `gh` doesn't work. |
| SSH remotes (`git@github.com:…`) | Every key in the workspace SSH agent: the workspace owner's forwarded agent, or the owner's Coder key |

- **Connect GitHub** in claude.ai, under **Settings → Connectors → GitHub**. Nothing in the workspace stands in for it. When the connection is missing or has expired, the session fails before Claude starts, and `/tmp/claude-runner-<n>.log` shows `Repository access validation failed` with `GitHub authentication required. Please reconnect your GitHub account.` Reconnect, then start the session again. Until then the runner exits and restarts after each attempt, and the session may be retried on other runners.
- **Log in to `gh` once in the workspace** with `gh auth login`. Sessions then use your login for `gh`, with GraphQL and every repository you can reach. Without a login, sessions use the GitHub MCP tools, which reach only the repositories attached to the session.
- **Tell Claude to use `gh`.** Claude's built-in instructions in a runner session prefer the GitHub MCP tools, and use `gh` only when your own instructions name it. Add a line such as "Use `gh` for GitHub operations; it is logged in as me." to `~/.claude/CLAUDE.md`. The runner copies `~/.claude` into every session.
- **Your Coder key is the same in all your workspaces.** `coder publickey` prints one key per Coder user, so adding it to GitHub lets SSH push as you from every runner workspace you own, for every session on it.
- **SSH offers every key the agent holds.** With an agent forwarded from your computer, sessions can sign with all of its keys, not only your GitHub key, for as long as you stay connected.

### Who can use the runner

**A runner workspace is personal. Don't share its environment.** An environment is a pool: every runner that uses its secret, in this workspace or any other, takes the next session from anyone who can start sessions in that environment. The runner's label decides nothing.

- A session from another person would run as your Unix user, with your SSH agent, your Coder key, and any credentials stored in the workspace. Its SSH pushes would act as you, and no template setting can prevent that: any process in a workspace can use the owner's Coder key, through `coder gitssh` or the workspace agent.
- Each person who wants a runner creates their own environment and their own runner workspace.
- Use a separate environment for each kind of runner you want to choose between, for example one per operating system. Sessions go to whichever runner is free, with no routing by label or platform.
