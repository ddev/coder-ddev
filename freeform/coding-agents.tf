locals {
  coding_agent_options = {
    claude = "Claude Code"
    codex  = "Codex CLI"
  }
  selected_coding_agents      = toset(jsondecode(data.coder_parameter.coding_agents.value))
  coding_agent_directory      = local.workspace_home
  codex_remote_enabled        = contains(local.selected_coding_agents, "codex") && try(tobool(data.coder_parameter.codex_remote_control[0].value), false)
  codex_skip_permissions      = contains(local.selected_coding_agents, "codex") && try(tobool(data.coder_parameter.codex_skip_permissions[0].value), false)
  codex_permission_flag       = local.codex_skip_permissions ? " --skip-permissions" : ""
  # The container, including /etc, is recreated on each start, so the file only needs writing.
  codex_system_config         = "default_permissions = \":danger-full-access\"\napproval_policy = \"never\"\n"
  codex_system_config_command = local.codex_skip_permissions ? "printf '%s' '${base64encode(local.codex_system_config)}' | base64 -d | sudo -n install -D -m 0644 /dev/stdin /etc/codex/config.toml; " : ""
  codex_container_setup       = contains(local.selected_coding_agents, "codex") ? "sudo chown coder:coder /home/coder; ${local.codex_system_config_command}" : ""
  codex_remote_source         = "printf '%s' '${filebase64("${path.module}/codex-remote.py")}' | base64 -d"
  codex_remote_arguments      = "\"$(printf '%s' '${base64encode(data.coder_workspace.me.name)}' | base64 -d)\" \"$(printf '%s' '${base64encode(local.coding_agent_directory)}' | base64 -d)\" '${data.coder_workspace.me.id}'"
  codex_helper_command        = "python3 -u \"$HOME/.local/lib/ddev-freeform/codex-remote.py\""
  codex_remote_startup        = local.codex_remote_enabled ? "${local.codex_helper_command} start ${local.codex_remote_arguments}" : ""

}

data "coder_parameter" "coding_agents" {
  name         = "coding_agents"
  display_name = "Coding agents"
  description  = "Choose which coding agents to set up. Deselecting one hides its apps and settings; it does not uninstall it or delete its data."
  type         = "list(string)"
  form_type    = "multi-select"
  default      = jsonencode(["claude"])
  mutable      = true
  order        = 9
  dynamic "option" {
    for_each = local.coding_agent_options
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
    Chat in the ChatGPT desktop app while Codex works in this workspace. After the workspace starts, click **Connect Codex** to sign in and get a pairing code for the desktop app. See [Connect Codex Remote](https://docs.coder.ddev.com/freeform/codex-desktop/).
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
    Run Codex commands without approval prompts or its own sandbox, relying on the workspace container for isolation. On by default because Codex's sandbox cannot start on the Coder hosts, so each command would otherwise fail once and then wait for an approval review. Takes effect on restart.
  EOT
  type         = "bool"
  form_type    = "switch"
  default      = "true"
  mutable      = true
  order        = 22
}

module "codex" {
  count               = contains(local.selected_coding_agents, "codex") ? data.coder_workspace.me.start_count : 0
  source              = "registry.coder.com/coder-labs/codex/coder"
  version             = "5.5.0"
  agent_id            = coder_agent.main.id
  workdir             = local.coding_agent_directory
  manage_config       = false
  pre_install_script  = <<-EOT
    #!/usr/bin/env bash
    set -euo pipefail
    # The workspace image includes both packages; this covers older image versions.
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
      echo "Codex permission bypass is enabled; skipping the sandbox check."
    elif output=$(codex sandbox -- /usr/bin/true 2>&1); then
      echo "Codex sandbox check passed."
    else
      printf 'Codex sandbox check failed:\n%s\n' "$output"
      echo "Sandboxed commands will fail and need approval to rerun. See https://docs.coder.ddev.com/self-hosting/codex-sandbox/"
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
