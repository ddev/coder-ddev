locals {
  # Downstream templates can require an agent while offering the others as extras.
  required_coding_agents = []
  default_coding_agents  = ["claude"]
  coding_agent_options = {
    claude = "Claude Code"
    codex  = "Codex CLI"
  }
  selected_coding_agents      = setunion(toset(jsondecode(data.coder_parameter.coding_agents.value)), toset(local.required_coding_agents))
  coding_agent_directory      = local.workspace_home
  codex_remote_enabled        = contains(local.selected_coding_agents, "codex") && try(tobool(data.coder_parameter.codex_remote_control[0].value), false)
  codex_skip_permissions      = contains(local.selected_coding_agents, "codex") && try(tobool(data.coder_parameter.codex_skip_permissions[0].value), false)
  codex_permission_flag       = local.codex_skip_permissions ? " --skip-permissions" : ""
  codex_system_config_command = "printf '%s' '${filebase64("${path.module}/codex-system-config.sh")}' | base64 -d | sudo -n bash -s -- '${local.codex_skip_permissions}'"
  codex_remote_source         = "printf '%s' '${filebase64("${path.module}/codex-remote.py")}' | base64 -d"
  codex_remote_arguments      = "\"$(printf '%s' '${base64encode(data.coder_workspace.me.name)}' | base64 -d)\" \"$(printf '%s' '${base64encode(local.coding_agent_directory)}' | base64 -d)\" '${data.coder_workspace.me.id}'"
  codex_helper_command        = "python3 -u \"$HOME/.local/lib/ddev-freeform/codex-remote.py\""
  codex_remote_startup        = local.codex_remote_enabled ? "${local.codex_helper_command} start ${local.codex_remote_arguments}" : ""

}

data "coder_parameter" "coding_agents" {
  name         = "coding_agents"
  display_name = "Coding agents"
  description  = "Choose optional agent integrations. Claude is selected by default to preserve existing workspace settings. Removing an integration hides its apps and startup hooks; it does not uninstall binaries or delete saved data."
  type         = "list(string)"
  form_type    = "multi-select"
  default      = jsonencode(local.default_coding_agents)
  mutable      = true
  order        = 9
  dynamic "option" {
    for_each = { for key, label in local.coding_agent_options : key => label if !contains(local.required_coding_agents, key) }
    content {
      name  = option.value
      value = option.key
    }
  }
}

data "coder_parameter" "codex_remote_control" {
  count        = contains(local.selected_coding_agents, "codex") ? 1 : 0
  name         = "codex_remote_control"
  display_name = "Codex: remote control"
  # Workspace data is unknown in Coder's creation preview and would hide the whole description.
  description = <<-EOT
    Control Codex in this workspace from the ChatGPT desktop app. Codex works with this workspace's files, tools and DDEV projects while you chat on your computer.

    **Extra setup required:** after the workspace starts and Codex finishes installing, click **Connect Codex** on the Coder workspace page. Keep the tab open while you sign in. The same tab then displays your desktop pairing code. You do not need to run terminal commands or configure SSH on your computer.

    **Connect your desktop:** in the ChatGPT desktop app on your computer, open **Settings > Connections > Control other devices** and add this workspace using the pairing code from **Connect Codex**. Complete sign-in with the same ChatGPT account and workspace on both sides.

    **Workspace project:** the template creates a project named after your workspace, rooted at `/home/coder`, and prepares an empty starter chat with the workspace name. This is the same starting folder used by Claude Remote, ready before any DDEV site exists. No prompt is sent and no model work starts during setup.

    **Start chatting:** open **Codex** on the Coder workspace page and send your first message. After pairing, find the chat in **Recent** in your desktop app and continue there. Empty chats do not appear in Recent yet. To start a desktop chat, open a new chat and click the current environment above the message box. Choose **Remote**, select your workspace, then **Choose project**. On first use, choose **New remote project** and select your workspace folder. Several chats can use that project.

    **Organize your desktop:** create a sidebar section with a name of your choice, then drag the chat from **Recent** into it. Sections organize your chat list; they do not change the chat's working folder or remote environment. The workspace project is not added to the desktop sidebar automatically.

    Remote Control starts again on subsequent workspace starts once signed in. The workspace must be running and connected. Requires ChatGPT sign-in and a desktop app with Remote Control support. The separate **Codex: dangerously skip permissions** switch controls workspace permission defaults. Disabling Remote Control does not revoke paired devices.
  EOT
  type        = "bool"
  form_type   = "switch"
  default     = "false"
  mutable     = true
  order       = 21
}

data "coder_parameter" "codex_skip_permissions" {
  count        = contains(local.selected_coding_agents, "codex") ? 1 : 0
  name         = "codex_skip_permissions"
  display_name = "Codex: dangerously skip permissions"
  description  = <<-EOT
    Allow Codex to run commands without approval prompts or its own sandbox. It relies on the workspace container for isolation and can access everything available to the workspace user, including projects, databases, credentials and sudo.

    Applies to the **Codex** terminal button and supplies Full access defaults for new remote chats when the system configuration is template-managed. Independent system configuration is preserved. Desktop choices and user/project settings can override those defaults; check the permissions control in a new desktop chat. Turning this off takes effect after a workspace restart and does not reset permissions already granted to existing chats.
  EOT
  type         = "bool"
  form_type    = "switch"
  default      = "false"
  mutable      = true
  order        = 22
}

module "codex" {
  count               = contains(local.selected_coding_agents, "codex") ? data.coder_workspace.me.start_count : 0
  source              = "registry.coder.com/coder-labs/codex/coder"
  version             = "5.5.0"
  agent_id            = coder_agent.main.id
  workdir             = local.coding_agent_directory
  codex_version       = "0.175.0"
  manage_config       = false
  pre_install_script  = <<-EOT
    #!/usr/bin/env bash
    set -euo pipefail
    packages=()
    if ! command -v bwrap >/dev/null 2>&1; then
      packages+=(bubblewrap)
    fi
    if [ '${local.codex_remote_enabled}' = 'true' ] && ! python3 -c 'import websocket' >/dev/null 2>&1; then
      packages+=(python3-websocket)
    fi
    if [ "$${#packages[@]}" -gt 0 ]; then
      sudo -n apt-get -o DPkg::Lock::Timeout=120 update
      sudo -n env DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=120 install -y --no-install-recommends "$${packages[@]}"
    fi
    bwrap --version
  EOT
  post_install_script = <<-EOT
    #!/usr/bin/env bash
    set -euo pipefail
    export PATH="$HOME/.local/bin:$PATH"
    # Keep app commands short: Coder sends them in the terminal WebSocket URL.
    helper_dir="$HOME/.local/lib/ddev-freeform"
    mkdir -p -- "$helper_dir"
    helper_file=$(mktemp "$helper_dir/codex-remote.py.XXXXXX")
    trap 'rm -f -- "$helper_file"' EXIT
    ${local.codex_remote_source} > "$helper_file"
    chmod 600 "$helper_file"
    mv -f -- "$helper_file" "$helper_dir/codex-remote.py"
    if [ '${local.codex_skip_permissions}' = 'true' ]; then
      echo "Codex terminal permission bypass is enabled."
      echo "System defaults are applied only to template-managed configuration; check the container startup messages."
      echo "Skipping the sandbox probe. Check effective desktop permissions; client and user overrides still apply."
    elif output=$(codex sandbox -- /usr/bin/true 2>&1); then
      echo "Codex sandbox check passed."
    else
      printf 'Codex sandbox check failed:\n%s\n' "$output"
      echo "Ask the Coder host administrator to check the bubblewrap AppArmor profile and user namespaces."
      echo "The opt-in skip-permissions switch uses workspace isolation instead; check that desktop chats inherit Full access or select it explicitly."
      echo "Codex remains installed for login and connection setup; sandboxed commands may fail."
    fi
    ${local.codex_remote_startup}
  EOT
}

resource "coder_app" "codex_remote_control" {
  count        = local.codex_remote_enabled ? data.coder_workspace.me.start_count : 0
  agent_id     = coder_agent.main.id
  slug         = "codex-pair"
  display_name = "Connect Codex"
  icon         = "/icon/openai.svg"
  order        = 14
  command      = <<-EOT
    #!/usr/bin/env bash
    export PATH="$HOME/.local/bin:$PATH"
    if [ ! -r "$HOME/.local/lib/ddev-freeform/codex-remote.py" ]; then
      echo "Codex setup is not ready. Wait for the Codex post-install script to finish, then reopen Connect Codex."
      exit 1
    fi
    exec ${local.codex_helper_command} pair ${local.codex_remote_arguments}
  EOT
}

resource "coder_app" "codex" {
  count        = contains(local.selected_coding_agents, "codex") ? data.coder_workspace.me.start_count : 0
  agent_id     = coder_agent.main.id
  slug         = "codex"
  display_name = "Codex"
  icon         = "/icon/openai.svg"
  order        = 13
  command      = <<-EOT
    #!/usr/bin/env bash
    set -e
    export PATH="$HOME/.local/bin:$PATH"
    cd -- "$(printf '%s' '${base64encode(local.coding_agent_directory)}' | base64 -d)"
    if ! command -v codex >/dev/null 2>&1 || [ ! -r "$HOME/.local/lib/ddev-freeform/codex-remote.py" ]; then
      echo "Codex setup is not ready. Wait for the Codex post-install script to finish, then reopen this app."
      exit 1
    fi
    exec ${local.codex_helper_command} launch ${local.codex_remote_arguments}${local.codex_permission_flag}
  EOT
}
