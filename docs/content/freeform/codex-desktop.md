# Connect Codex Remote

Codex Remote Control lets you chat in the ChatGPT desktop app on your computer while Codex works with the workspace's files, tools and DDEV projects. The workspace must be running.

To turn it on, select **Codex CLI** under **Coding agents** and enable **Codex: remote control**.

## Connect your desktop

1. After the workspace starts and Codex finishes installing, click **Connect Codex** on the workspace page.
2. The first time, it asks you to sign in to ChatGPT. Keep the tab open, open the sign-in link in another tab and enter the sign-in code there. Use the same ChatGPT account as your desktop app.
3. The tab then shows a **pairing code**. In the desktop app, open **Settings > Connections > Control other devices** and add the workspace with that code.
4. Close the **Connect Codex** tab.

Each click of **Connect Codex** makes a new pairing code, so reopen it if a code expires. You only pair once per workspace, not once per chat. See OpenAI's [Remote connections](https://learn.chatgpt.com/docs/remote-connections#pick-up-work-from-another-device).

If sign-in never finishes, device-code sign-in may need to be enabled in your ChatGPT security settings or by your ChatGPT workspace administrator.

## Start a chat

- **From the workspace page:** click **Codex** and send a message. Once paired, the chat also shows under **Recent** in the desktop app.
- **From the desktop app:** open a new chat, click the environment above the message box, choose **Remote**, then your workspace. The first time, choose **New remote project** and select `/home/coder`.

Setup creates a Codex project named after the workspace, rooted at `/home/coder`, and an empty starter chat. It sends no prompt. Empty chats don't appear in **Recent** until you send a message.

The **Codex** button opens the starter chat when you have no saved chats, and otherwise a picker of saved chats across all folders. Press Escape in the picker to start a new chat.

Several chats can run at once. They share the workspace's files, Docker and DDEV databases.

## SSH keys

Codex uses the workspace SSH agent: your own agent when you have one forwarded (VS Code, `coder ssh -A`), otherwise your Coder key. See [Git and SSH keys](../workspaces/editors-and-ssh.md#git-and-ssh-keys) to add that key to your Git host.

## Restarts and turning it off

Once you're signed in, Remote Control starts again on each workspace start. If it can't start, the Codex post-install log shows the error.

Turning the switch off removes the button on the next restart. It doesn't revoke paired devices; manage those in the desktop app under **Settings > Connections**.

## Permissions

**Codex: dangerously skip permissions** is on by default. Codex's own sandbox cannot start on the Coder hosts (see [Codex sandbox](../self-hosting/codex-sandbox.md)), so without it every command fails once and then waits for an approval review before it reruns. With it on, the workspace container is the isolation boundary, and Codex can reach everything the `coder` user can, including sudo.

The switch makes the **Codex** button skip approvals and the sandbox, and writes these defaults to `/etc/codex/config.toml` in the workspace for new desktop chats:

```toml
default_permissions = ":danger-full-access"
approval_policy = "never"
```

Your own `~/.codex/config.toml` and permission choices in the desktop app take precedence. Turning the switch off takes effect on the next restart.
