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
    Each name you list must match the DDEV project's name (`name:` in `.ddev/config.yaml`, set with `ddev config --project-name=...`), lowercased and with dots and underscores turned into hyphens. For example, list `client-site14` for a project named `Client-Site14` or `client_site14`. Use lowercase letters and digits, with single hyphens between them. If a project isn't listed, it has no app buttons, and its site is at a [port URL](multiple-projects.md#projects-you-havent-registered) that `ddev coder-setup` prints.

### Public Sharing

Off by default, so only you can open your sites. Turn it on to let anyone with the link open every listed project's site, without signing in. Mailpit and xhgui always stay private. See [Sharing your site](sharing.md).

### VS Code Extensions

Choose which extensions VS Code for Web installs. You can also install more extensions from the Extensions view at any time; they stay installed across restarts.

### Coding agents

Select **Claude Code**, **Codex CLI**, both, or neither. Claude Code is selected by default. Each agent's settings appear only when it is selected. Deselecting an agent hides its apps after a restart but doesn't uninstall it or delete its data.

Selecting Codex adds a **Codex** button that opens Codex in `/home/coder`. Sign in on first use.

**Codex: dangerously skip permissions** is on by default, because Codex's own sandbox can't start on the Coder hosts. See [Permissions](codex-desktop.md#permissions).

**Codex: remote control** is off by default. Turn it on to chat with Codex from the ChatGPT desktop app, then click **Connect Codex** to sign in and pair. See [Connect Codex Remote](codex-desktop.md).

### Enable Claude Code remote control

Off by default. Turn it on to control Claude Code running in this workspace from [claude.ai/code](https://claude.ai/code) or the Claude mobile app. **Claude Code: skip permission prompts** passes `--dangerously-skip-permissions`. See [Claude Code](../workspaces/ai-tools.md#claude-code-remote-control).

### Run a Claude Code self-hosted runner

Off by default. Turn it on to have this workspace run sessions you start on claude.ai/code in a self-hosted environment. **Claude Code runner: concurrent sessions** sets how many run at once (1 to 4). This can't be combined with remote control, and the workspace should be used only for the runner. See [Claude Code](../workspaces/ai-tools.md#claude-code-self-hosted-runner).

### Dotfiles URL and Dotfiles Branch

Empty by default. Enter the URL of your dotfiles repository to use your own shell and Git settings in the workspace. See [Dotfiles](../workspaces/dotfiles.md).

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
