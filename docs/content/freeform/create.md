# Creating a Freeform Workspace

## From the web

1. Open [the freeform template](https://coder.ddev.com/templates/coder/freeform/workspace?mode=manual).
2. Give the workspace a **name**, for example `client-site`. The name appears in all of the workspace's URLs.
3. Fill in the settings described below, or leave the defaults.
4. Click **Create workspace**. The workspace is usually ready in about a minute; you can watch the startup log on the workspace page.

## Settings

You can change every setting below later. On the workspace page, open **Settings → Parameters**, change the value, then restart the workspace. Changes take effect on the next start.

### DDEV project names

A comma-separated list of the DDEV projects you plan to run, for example `shop,blog`. For each name, the workspace gets:

- an app button for the site, labeled with the project name,
- a **Mailpit (name)** button for captured email,
- an **xhgui (name)** button for profiling.

Leave it empty to register one project using the lowercase workspace name. For example, a workspace named `Client-Site14` registers `client-site14`. DDEV can keep the original `Client-Site14` project name.

!!! warning "Names must match the DDEV project"
    Each name you list must match the DDEV project's name (`name:` in `.ddev/config.yaml`, set with `ddev config --project-name=...`), lowercased and with dots and underscores turned into hyphens. For example, list `client-site14` for a project named `Client-Site14` or `client_site14`. Use lowercase letters and digits, with single hyphens between them. If a project isn't listed, its site has no app button and no working URL. `ddev coder-setup` warns you when this happens and names the value to add.

### Public Sharing

Off by default, so only you can open your sites. Turn it on to let anyone with the link open every listed project's site, without signing in. Mailpit and xhgui always stay private. See [Sharing your site](sharing.md).

### VS Code Extensions

Choose which extensions VS Code for Web installs. You can also install more extensions from the Extensions view at any time; they stay installed across restarts.

### Coding agents

Select **Claude Code**, **Codex CLI**, both, or neither. Claude is selected by default so existing remote-control and runner settings remain available on upgrade. Selecting Claude exposes its remote-control, permission and runner settings. Permission and capacity settings only take effect when their corresponding mode is enabled. All Claude settings disappear when Claude is deselected. The existing parameter names and types are retained. The base image still includes Claude even when its integrations are deselected.

Selecting Codex installs it through the [Codex registry module](https://registry.coder.com/modules/coder-labs/codex) (`5.5.0`) and adds a **Codex** terminal app. The template installs Ubuntu's `bubblewrap` package before Codex and checks its sandbox after installation when skip-permissions is off. Wait for the Codex installation script to finish, then open the app and complete login and project trust yourself. The app starts in `/home/coder`, the same directory as Claude Remote. No DDEV project or separate project folder is required first. Use the terminal to work in another DDEV project. Codex runs on the workspace host, so use `ddev exec` for commands inside your project's container.

The **Codex** button opens an empty workspace-named starter chat once signed in when there are no saved interactive chats for your account in this workspace, or opens the picker across all folders when chats exist, including desktop-created chats. Press Escape in the picker to start a new chat. No saved-session setting is needed. Your Codex configuration and authentication are preserved. Installation logs are under `~/.coder-modules/coder-labs/codex/logs/`.

**Codex: dangerously skip permissions** defaults off and appears only when Codex is selected. When on, the **Codex** app button passes `--dangerously-bypass-approvals-and-sandbox`, including when opening saved sessions. Codex then relies on the workspace container for isolation and can access everything available to its user, including projects, databases, credentials and sudo. The startup sandbox probe is skipped in this mode. This does not change host AppArmor policy.

This switch also writes Full access and no-approval defaults to `/etc/codex/config.toml` inside the workspace before its agent starts. New desktop/SSH chats can inherit them; user/project configuration and explicit desktop choices can override them. Check the permissions control in a new remote chat after reconnecting; desktop adoption remains to be tested end to end. Turning the switch off or deselecting Codex removes only the template-owned defaults on restart and stops adding the terminal bypass flag. It preserves user configuration, independently managed system configuration and existing chat permissions. See [permission modes](codex-desktop.md#permission-modes).

**Codex: remote control** defaults off. Enable it to chat from the ChatGPT desktop app on your computer while Codex works in this workspace. **Extra setup is required:** click **Connect Codex** on the workspace page after installation. It guides you through ChatGPT sign-in when needed, starts Remote Control, and displays a separate pairing code. In your desktop app, open **Settings > Connections > Control other devices** and add this workspace using that code. The template creates a workspace-named project rooted at `/home/coder` and an empty starter chat with the workspace name, without sending a prompt. Open **Codex** on the Coder workspace page and send your first message; then find the chat in **Recent** in the desktop app. Empty chats are not shown in Recent yet. To organize chats, create a desktop sidebar section with any name you choose and drag the chat into it. This does not change the chat's folder or remote environment. No desktop project is required, and the workspace project is not added to the sidebar automatically. Several chats share one connection; there is no instance-count setting or pairing step per chat. Follow [Connect Codex Remote](codex-desktop.md).

Changing agent selections requires a workspace restart. Deselecting Codex removes its apps and installation pipeline while retaining its binary, configuration and saved sessions on the home volume. It does not revoke paired devices; manage those in Codex. Wait for active agents to finish before restarting. No task prompt is submitted by this integration. This does not add AgentAPI.

### Enable Claude Code remote control

Off by default. Turn it on to control Claude Code running in this workspace from [claude.ai/code](https://claude.ai/code) or the Claude mobile app. **Claude Code: skip permission prompts** passes `--dangerously-skip-permissions`. See [Claude Code](../workspaces/ai-tools.md#claude-code-remote-control).

### Run a Claude Code self-hosted runner

Off by default. Turn it on to have this workspace run sessions you start on claude.ai/code in a self-hosted environment. **Claude Code runner: concurrent sessions** sets how many run at once (1 to 4). This can't be combined with remote control, and the workspace should be used only for the runner. See [Claude Code](../workspaces/ai-tools.md#claude-code-self-hosted-runner).

## From the command line

With the [Coder CLI](../workspaces/coder-cli.md) logged in to coder.ddev.com:

```bash
coder create --template freeform my-workspace
```

The CLI asks for each setting. Because a list of project names contains commas, put it in a file instead of using `--parameter`, which splits values on commas:

```bash
cat > params.yaml <<'YAML'
project_names: "shop,blog"
YAML
coder create --template freeform my-workspace --rich-parameter-file params.yaml --yes
```

## Resources

Each workspace gets the CPU, memory and disk that coder.ddev.com allocates to every workspace. You don't choose them when creating it. If you need more, [open an issue](https://github.com/ddev/coder-ddev/issues) to discuss your use case.
