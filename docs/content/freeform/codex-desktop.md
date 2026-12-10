# Connect Codex Remote

Codex Remote Control lets you chat in the ChatGPT desktop app on your computer while Codex works with the Coder workspace's files, tools and DDEV projects. The workspace must be running and connected.

Select **Codex CLI** under **Coding agents**, then enable **Codex: remote control**. It defaults off. **Extra setup is required:** after installation, use **Connect Codex** to sign in and connect your desktop app. No terminal commands or local SSH configuration are needed.

## Connect your desktop

1. Wait for the workspace's Codex installation scripts to finish, then click **Connect Codex** on the Coder workspace page.
2. On first use, the button opens a ChatGPT sign-in flow in the terminal. Keep the Connect Codex tab open. Open the displayed link in another tab and enter the **sign-in code** there. Complete authentication yourself. Use the same ChatGPT account and workspace as your desktop app. Already signed-in workspaces skip this step.
3. The button starts Remote Control, prepares the workspace project and an empty starter chat, then displays a separate **pairing code**. In the ChatGPT desktop app on your computer, open **Settings > Connections > Control other devices** and add this workspace using that code. The sign-in code and pairing code serve different purposes.
4. Once paired, close the **Connect Codex** tab.

Pairing codes are generated only when you click **Connect Codex**, never during installation or in startup logs. Reopen the button to generate a fresh code when one expires. Once connected, select this remote environment for further chats; do not repeat pairing for each chat. OpenAI documents the desktop connection controls in [Remote connections](https://learn.chatgpt.com/docs/remote-connections#pick-up-work-from-another-device). Remote Control availability and labels depend on the desktop release.

## Start a chat from the Coder workspace

Click **Codex** on the workspace page and send your first message. Once paired, open **Recent** in the desktop app to continue the chat.

## Start a chat from the desktop app

1. Open a new chat. To choose where it runs, click the current environment above the message box (often **This computer**).
2. Choose **Remote**, then select your workspace. Look for **Ready to use**.
3. Click **Choose project**. The first time, choose **New remote project** and select `/home/coder`. The workspace name makes a convenient label. On later visits, choose your saved project.
4. Send your first message.

## Workspace project and starter chat

The template creates a Codex project named after the workspace, rooted at `/home/coder`. It does not create a nested folder or a DDEV site. `/home/coder` already exists and is the starting folder used by Claude Remote and the Codex terminal button.

After sign-in, setup prepares one empty starter chat and initially names it after the workspace. Creating and naming this chat sends no prompt and starts no model turn. Setup retries and workspace restarts reuse the saved starter ID; they do not create a chat each time or overwrite a title you have changed. The starter can open in the terminal before you type anything, but does not appear in desktop Recent until you send a message.

The project is registered in the workspace's Codex service. It does not automatically appear as a project in the desktop sidebar. The template reuses an existing project for the same folder and preserves its name and explicit trust choices. For a new workspace, it marks `/home/coder` trusted. Existing untrusted choices are respected, so Codex may still ask you to confirm trust.

## Organize chats in the desktop app

1. Find your workspace chat in **Recent** after pairing and sending its first message.
2. Create a section in the desktop sidebar and give it a name of your choice.
3. Drag the chat from **Recent** into that section. You can group other workspace chats there too.

A desktop section organizes the chat list. Moving a chat into it does not change its working folder, remote environment or permissions. You do not need to create a desktop project for this workflow.

## Multiple chats

Start another desktop chat and select the connected workspace as its remote environment. You can drag that chat into your desktop section too. Several chats can use the same remote connection and background server; they do not need separate pairing codes. Account limits and workspace CPU and memory still apply.

Chats share files, Docker and DDEV databases. Separate Git worktrees isolate checkout changes, but independent databases require separate DDEV projects too.

## Codex terminal button

The **Codex** button on the Coder workspace page opens Codex in `/home/coder`. On first use, follow its sign-in and folder-trust prompts. Once signed in, with no saved interactive chats for your account in this workspace, it opens the empty workspace-named starter chat. Otherwise it opens the picker across all folders, including chats created from the desktop app. The picker shows each chat's folder; resuming a chat in another folder may ask which folder to use. Press Escape in the picker to start a new chat instead. From a workspace terminal, `codex resume --all` opens the same view across folders. `/resume` inside Codex uses its own picker filters.

There is no saved-session setting to configure. The launcher checks Codex history and prepares the starter only when needed, without sending a model prompt. If history cannot be checked, it opens Codex directly and prints a `/resume` hint. Configuration and authentication are preserved.

## Startup and disabling

When Remote Control is enabled, subsequent workspace starts start its background service once you are signed in. On an unsigned-in workspace, startup asks you to click **Connect Codex**. Startup never opens a sign-in flow or generates a pairing code. Completing setup through the button does not require a workspace restart.

Turning the switch off or deselecting Codex removes the button and template startup hook on restart. It does not erase projects, clear folder trust or revoke paired devices. Manage connections in the desktop app's **Settings > Connections**. To stop the current service, finish active work and run `codex remote-control stop` in a workspace terminal; this stops the shared daemon and may disconnect other clients.

## Connection troubleshooting

### Sign-in cannot finish

Device-code sign-in may need enabling in your ChatGPT security settings or by your ChatGPT workspace administrator. The button checks sign-in again before starting Remote Control. Failed or cancelled sign-in stops setup and gives retry instructions. You can also sign in using the **Codex** terminal button, then reopen **Connect Codex**; no separate login command is needed. See [Codex authentication](https://learn.chatgpt.com/docs/auth#sign-in-with-device-code).

### Chats and folders differ between desktop and terminal

The starter chat uses `/home/coder`. A new desktop chat created by selecting only the remote environment can use its own folder under `/home/coder/Documents/Codex/`. Both kinds of chat can appear in Recent and can be dragged into a desktop section. A section does not make their working folders the same.

The **Codex** terminal button shows saved interactive chats across folders. The template does not move existing chats or change their folders. To choose a specific repository as the default folder for new desktop chats, you can separately add a desktop remote project for that folder.

### Workspace project or starter setup fails

A setup error does not stop pairing. Open **Codex** on the workspace page to start chatting. The launcher falls back to the normal Codex interface when history or starter setup is unavailable. Registration uses Codex's experimental project API over a private Unix socket.

## Optional SSH fallback

You can still use the desktop app's SSH connection route. Run `coder config-ssh --no-wildcard` on your own computer while signed into the workspace's Coder deployment. It discovers your own workspaces; accessing a workspace owned by another user may need an explicit owner-qualified `coder ssh` ProxyCommand. Refresh in the desktop app rereads local SSH aliases; it does not discover Coder workspaces directly. See [Coder CLI](../workspaces/coder-cli.md) and OpenAI's [SSH connection guide](https://learn.chatgpt.com/docs/remote-connections#connect-to-an-ssh-host).

## Permission modes

**Codex: dangerously skip permissions** defaults off. Enabling it launches the **Codex** terminal app without Codex's own sandbox or approval prompts. The workspace container remains the isolation boundary; all resources accessible to the workspace user, including sudo, are in scope. It also applies when that app opens the saved-session picker.

Before the Coder agent starts, enabling this switch also writes `/etc/codex/config.toml` **inside the workspace container**:

```toml
default_permissions = ":danger-full-access"
approval_policy = "never"
```

These are defaults for new Codex sessions, including an SSH app server that uses the workspace configuration. User/project configuration and explicit client choices take precedence; managed requirements can still restrict access. Older `sandbox_mode` settings take precedence over permission profiles. See OpenAI's [configuration precedence](https://learn.chatgpt.com/docs/config-file/config-basic) and [permission profiles](https://learn.chatgpt.com/docs/permissions).

The template preserves `~/.codex/config.toml`. If `/etc/codex/config.toml` is independently managed or symlinked, startup preserves it and reports that the system defaults were not applied. The workspace still starts and the terminal button's explicit bypass still applies; check desktop permissions separately. Turning the switch off or deselecting Codex removes that file only if it still exactly matches the template-owned content. An administrator-edited file is retained, and its settings may still enable full access. No change is made to the Docker host's configuration or AppArmor policy.

After changing the switch, finish active work, restart the workspace, reconnect the desktop connection and create a **new chat**. Check its permissions control. Desktop adoption of these defaults still needs an end-to-end test; if the app retains another permission choice, select **Full access** explicitly. Existing chats and user-saved defaults are not reset, and turning the switch off does not revoke permissions already granted to a chat.

## Sandbox checks

The installer ensures the distribution's `bwrap` executable is available, then runs `codex sandbox -- /usr/bin/true` when the skip-permissions switch is off. When the switch is on, the log explicitly reports that the probe is skipped because full access is requested for the terminal launcher and system defaults. Higher-priority user or desktop settings may still request sandboxing. This check sends no model prompt. See the **Codex** pre-install and post-install logs in Coder, or `~/.coder-modules/coder-labs/codex/logs/`.

If the check fails, Codex remains installed for login and connection setup, but sandboxed coding commands may fail. A `Failed RTM_NEWADDR: Operation not permitted` or user-namespace error needs the [host sandbox prerequisites](../self-hosting/codex-sandbox.md) checked by the administrator. Installing bubblewrap alone does not load a missing host AppArmor policy.

An existing background server may retain startup warnings after prerequisites change. Finish active work before restarting that server through the desktop connection controls. Opening another terminal alone may reuse the same server.
