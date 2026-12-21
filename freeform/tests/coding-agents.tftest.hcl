mock_provider "coder" {
  mock_data "coder_workspace" {
    defaults = { start_count = 1, id = "test-workspace", name = "project", access_url = "https://coder.example.test" }
  }
  mock_data "coder_workspace_owner" {
    defaults = { name = "testuser" }
  }
  mock_data "coder_parameter" {
    defaults = { value = "[]" }
  }
}
mock_provider "docker" {}

run "no_integrations" {
  command = plan
  assert {
    condition     = length(module.codex) == 0 && length(coder_app.codex) == 0 && length(data.coder_parameter.codex_remote_control) == 0 && length(coder_app.codex_remote_control) == 0 && length(data.coder_parameter.codex_skip_permissions) == 0
    error_message = "Unselected Codex must have no installer, app or settings."
  }
  assert {
    condition     = !module.claude_remote_control.enabled && !module.claude_self_hosted_runner.enabled
    error_message = "Unselected Claude must not start remote control or a runner."
  }
}

run "codex_only" {
  command = plan
  override_data {
    target = data.coder_parameter.coding_agents
    values = { value = "[\"codex\"]" }
  }
  assert {
    condition     = length(module.codex) == 1 && length(coder_app.codex) == 1
    error_message = "Codex selection must provide installation, launcher and conditional settings."
  }
  assert {
    condition     = !module.claude_remote_control.enabled && !module.claude_self_hosted_runner.enabled && endswith(trimspace(coder_app.codex[0].command), "launch ${local.codex_remote_arguments}")
    error_message = "Codex-only must leave Claude integrations off and launch an interactive Codex session without a prompt."
  }
  assert {
    condition     = length(coder_app.codex_remote_control) == 0 && data.coder_parameter.codex_remote_control[0].default == "false" && local.codex_remote_startup == ""
    error_message = "Remote control must remain opt-in, with no background startup by default."
  }
  assert {
    condition     = data.coder_parameter.codex_skip_permissions[0].default == "true"
    error_message = "Codex should default to workspace isolation, since its sandbox cannot start on Coder hosts."
  }
}

run "codex_permissions_off" {
  command = plan
  override_data {
    target = data.coder_parameter.coding_agents
    values = { value = "[\"codex\"]" }
  }
  override_data {
    target = data.coder_parameter.codex_skip_permissions[0]
    values = { value = "false" }
  }
  assert {
    condition     = !local.codex_skip_permissions && !strcontains(coder_app.codex[0].command, "--skip-permissions") && !strcontains(local.codex_container_setup, "/etc/codex")
    error_message = "Turning the switch off must keep Codex's own sandbox and approvals."
  }
}

run "codex_skip_permissions" {
  command = plan
  override_data {
    target = data.coder_parameter.coding_agents
    values = { value = "[\"codex\"]" }
  }
  override_data {
    target = data.coder_parameter.codex_skip_permissions[0]
    values = { value = "true" }
  }
  assert {
    condition     = endswith(trimspace(coder_app.codex[0].command), "launch ${local.codex_remote_arguments} --skip-permissions") && !module.claude_remote_control.enabled
    error_message = "The selected Codex launcher should receive the explicit bypass flag independently of Claude."
  }
}

run "codex_system_defaults_before_agent" {
  command = plan
  override_data {
    target = data.coder_parameter.coding_agents
    values = { value = "[\"codex\"]" }
  }
  override_data {
    target = data.coder_parameter.codex_skip_permissions[0]
    values = { value = "true" }
  }
  assert {
    condition     = strcontains(local.codex_container_setup, "install -D -m 0644 /dev/stdin /etc/codex/config.toml; ") && strcontains(local.codex_system_config, "approval_policy = \"never\"")
    error_message = "Skipping permissions must write Codex's full-access defaults before the agent starts."
  }
}

run "claude_only_preserves_upstream_agent" {
  command = plan
  override_data {
    target = data.coder_parameter.coding_agents
    values = { value = "[\"claude\"]" }
  }
  assert {
    condition     = local.codex_container_setup == "" && coder_agent.main.dir == "${local.workspace_home}/${data.coder_workspace.me.name}"
    error_message = "Claude-only workspaces must keep the upstream container command and agent directory."
  }
}

run "codex_remote_control" {
  command = plan
  override_data {
    target = data.coder_parameter.coding_agents
    values = { value = "[\"codex\"]" }
  }
  override_data {
    target = data.coder_parameter.codex_remote_control[0]
    values = { value = "true" }
  }
  assert {
    condition     = length(coder_app.codex_remote_control) == 1 && coder_app.codex_remote_control[0].slug == "codex-pair" && coder_app.codex_remote_control[0].display_name == "Connect Codex" && strcontains(local.codex_remote_arguments, base64encode("project")) && strcontains(local.codex_remote_arguments, base64encode("/home/coder")) && local.coding_agent_directory == local.workspace_home
    error_message = "Pairing must use this workspace name and the same home folder as Claude."
  }
  assert {
    condition     = length(module.codex[0].scripts) == 3
    error_message = "Codex must run prerequisites, CLI installation and the post-install checks/startup."
  }
}

run "remote_pairing_is_only_on_click" {
  command = plan
  override_data {
    target = data.coder_parameter.coding_agents
    values = { value = "[\"codex\"]" }
  }
  override_data {
    target = data.coder_parameter.codex_remote_control[0]
    values = { value = "true" }
  }
  assert {
    condition     = strcontains(local.codex_remote_startup, " start ") && !strcontains(local.codex_remote_startup, " pair ") && strcontains(coder_app.codex_remote_control[0].command, " pair ")
    error_message = "Startup must never generate pairing codes; only the user-opened button may pair."
  }
}

run "mixed_agents_preserve_claude" {
  command = plan
  override_data {
    target = data.coder_parameter.coding_agents
    values = { value = "[\"claude\",\"codex\"]" }
  }
  override_data {
    target = module.claude_remote_control.data.coder_parameter.enable_claude_code[0]
    values = { value = "true" }
  }
  override_data {
    target = module.claude_remote_control.data.coder_parameter.claude_code_skip_permissions[0]
    values = { value = "true" }
  }
  assert {
    condition     = module.claude_remote_control.enabled && strcontains(module.claude_remote_control.startup_script, "--dangerously-skip-permissions") && length(module.codex) == 1
    error_message = "Selecting Codex alongside Claude must preserve the saved Claude flags."
  }
  assert {
    condition     = endswith(trimspace(coder_app.codex[0].command), "launch ${local.codex_remote_arguments}")
    error_message = "The Codex button must use automatic history selection alongside Claude."
  }
}

run "stopped_codex" {
  command = plan
  override_data {
    target = data.coder_parameter.coding_agents
    values = { value = "[\"codex\"]" }
  }
  override_data {
    target = data.coder_workspace.me
    values = { start_count = 0, id = "test-workspace", name = "project" }
  }
  override_data {
    target = data.coder_parameter.codex_remote_control[0]
    values = { value = "true" }
  }
  assert {
    condition     = length(module.codex) == 0 && length(coder_app.codex) == 0 && length(coder_app.codex_remote_control) == 0
    error_message = "A stopped workspace must retain settings but have no Codex installer or app."
  }
}

run "legacy_default" {
  command = plan
  assert {
    condition     = data.coder_parameter.coding_agents.default == "[\"claude\"]"
    error_message = "The new parameter must default to Claude for existing workspace upgrades."
  }
}

run "home_ready_before_agent" {
  command = plan
  override_data {
    target = data.coder_parameter.coding_agents
    values = { value = "[\"codex\"]" }
  }
  assert {
    condition     = startswith(docker_container.workspace[0].command[2], "sudo chown coder:coder /home/coder; ") && endswith(local.codex_container_setup, "; ")
    error_message = "The bind-mounted home must be writable before the agent starts, and a setup failure must not stop the agent from starting."
  }
}

run "terminal_commands_fit_connection_requests" {
  command = plan
  override_data {
    target = data.coder_parameter.coding_agents
    values = { value = "[\"codex\"]" }
  }
  override_data {
    target = data.coder_parameter.codex_remote_control[0]
    values = { value = "true" }
  }
  assert {
    condition     = length(urlencode(coder_app.codex[0].command)) < 4096 && length(urlencode(coder_app.codex_remote_control[0].command)) < 4096
    error_message = "Terminal app commands travel in WebSocket URLs: install large helpers on disk rather than embedding them in launchers."
  }
  assert {
    condition     = local.codex_helper_command == "python3 -u \"$HOME/.local/lib/ddev-freeform/codex-remote.py\""
    error_message = "Both launchers must run the installed helper with stdin available for interactive sign-in."
  }
}
