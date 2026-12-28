override_data {
  target = data.coder_parameter.coding_agents
  values = { value = "[\"claude\"]" }
}

mock_provider "coder" {
  mock_data "coder_workspace" {
    defaults = {
      start_count = 1
      id          = "mock-workspace-id"
      name        = "test-workspace"
    }
  }
  mock_data "coder_workspace_owner" {
    defaults = {
      name = "testuser"
    }
  }
  # Default mock for coder_parameter. vscode_extensions expects "[]" (valid JSON array).
  # project_names falls back to workspace name when value is "[]" (handled in locals).
  mock_data "coder_parameter" {
    defaults = {
      value = "[]"
    }
  }
}

mock_provider "docker" {}

run "plan_succeeds_with_defaults" {
  command = plan
}

run "container_created_when_started" {
  command = plan
  assert {
    condition     = length(docker_container.workspace) == 1
    error_message = "docker_container.workspace must be created when start_count=1"
  }
}

run "single_project_default" {
  command = plan
  assert {
    condition     = length(coder_app.ddev_web) == 1
    error_message = "should have exactly 1 coder_app.ddev_web with default (workspace name)"
  }
  assert {
    condition     = contains(keys(coder_app.ddev_web), "test-workspace")
    error_message = "default project slug should be the workspace name"
  }
}

run "mixed_case_workspace_default" {
  command = plan
  variables {
    enable_adminer = true
  }
  override_data {
    target = data.coder_workspace.me
    values = { name = "Client-Site14", start_count = 1 }
  }
  override_data {
    target = data.coder_parameter.project_names
    values = { value = "" }
  }
  assert {
    condition = (
      coder_agent.main.env["CODER_PROJECT_NAMES"] == "client-site14" &&
      coder_app.ddev_web["client-site14"].slug == "client-site14" &&
      coder_app.mailpit["client-site14"].slug == "mailpit-client-site14" &&
      coder_app.xhgui["client-site14"].slug == "xhgui-client-site14" &&
      coder_app.adminer["client-site14"].slug == "adminer-client-site14"
    )
    error_message = "The workspace-derived project name must agree with DDEV registration and all app URLs."
  }
}

run "project_name_field_validation" {
  command = plan
  assert {
    condition = alltrue([
      for value in ["", "  ", "x", "9", "client-site14", " shop , blog-2 "] :
      can(regex(data.coder_parameter.project_names.validation[0].regex, value))
    ])
    error_message = "Allow a blank default, a single slug or a comma-separated list with optional whitespace."
  }
  assert {
    condition = alltrue([
      for value in ["Client-Site14", "-shop", "shop-", "my--site", "my_site", "my.site", "my site", ",shop", "shop,", "shop, ,blog", "shop, BadName"] :
      !can(regex(data.coder_parameter.project_names.validation[0].regex, value))
    ])
    error_message = "Reject invalid app slugs and empty entries anywhere in an explicit list."
  }
}

run "two_projects" {
  command = plan
  override_data {
    target = data.coder_parameter.project_names
    values = {
      value = "drupal,wordpress"
    }
  }
  assert {
    condition     = length(coder_app.ddev_web) == 2
    error_message = "should have 2 coder_app.ddev_web instances for two project names"
  }
  assert {
    condition     = contains(keys(coder_app.ddev_web), "drupal")
    error_message = "coder_app.ddev_web[\"drupal\"] should exist"
  }
  assert {
    condition     = contains(keys(coder_app.ddev_web), "wordpress")
    error_message = "coder_app.ddev_web[\"wordpress\"] should exist"
  }
}

run "two_projects_with_spaces" {
  command = plan
  override_data {
    target = data.coder_parameter.project_names
    values = {
      value = "drupal, wordpress"
    }
  }
  assert {
    condition     = length(coder_app.ddev_web) == 2
    error_message = "spaces around project names should be trimmed"
  }
}

run "sharing_disabled_by_default" {
  command = plan
  assert {
    condition     = coder_app.ddev_web["test-workspace"].share == "owner"
    error_message = "coder_app.ddev_web must default to share=owner"
  }
}

run "sharing_enabled_for_all_projects" {
  command = plan
  override_data {
    target = data.coder_parameter.project_names
    values = {
      value = "drupal,wordpress"
    }
  }
  override_data {
    target = data.coder_parameter.share_projects
    values = {
      value = "true"
    }
  }
  assert {
    condition     = coder_app.ddev_web["drupal"].share == "public"
    error_message = "coder_app.ddev_web[\"drupal\"] must be share=public when share_projects=true"
  }
  assert {
    condition     = coder_app.ddev_web["wordpress"].share == "public"
    error_message = "coder_app.ddev_web[\"wordpress\"] must be share=public when share_projects=true"
  }
  assert {
    condition     = coder_app.mailpit["drupal"].share == "owner"
    error_message = "coder_app.mailpit must stay share=owner even when share_projects=true"
  }
  assert {
    condition     = coder_app.xhgui["drupal"].share == "owner"
    error_message = "coder_app.xhgui must stay share=owner even when share_projects=true"
  }
}

run "adminer_off_by_default" {
  command = plan
  assert {
    condition     = length(coder_app.adminer) == 0
    error_message = "coder_app.adminer must not be created when enable_adminer=false"
  }
}

run "adminer_enabled" {
  command = plan
  variables {
    enable_adminer = true
  }
  assert {
    condition     = length(coder_app.adminer) == 1
    error_message = "coder_app.adminer must be created when enable_adminer=true"
  }
}

run "cpu_below_minimum" {
  command = plan
  variables {
    cpu = 0
  }
  expect_failures = [var.cpu]
}

run "cpu_above_maximum" {
  command = plan
  variables {
    cpu = 33
  }
  expect_failures = [var.cpu]
}

run "memory_below_minimum" {
  command = plan
  variables {
    memory = 1
  }
  expect_failures = [var.memory]
}

run "memory_above_maximum" {
  command = plan
  variables {
    memory = 129
  }
  expect_failures = [var.memory]
}

run "linuxbrew_volume_created" {
  command = plan
  assert {
    condition     = docker_volume.coder_linuxbrew.name == "coder-testuser-test-workspace-linuxbrew"
    error_message = "docker_volume.coder_linuxbrew must be named per the coder-<owner>-<workspace>-linuxbrew convention"
  }
}

run "claude_code_disabled_by_default" {
  command = plan
  assert {
    condition     = module.claude_remote_control.app_count == 0
    error_message = "module.claude_remote_control's coder_app.claude_code must not be created when enable_claude_code=false"
  }
}

run "claude_code_enabled" {
  command = plan
  override_data {
    target = module.claude_remote_control.data.coder_parameter.enable_claude_code[0]
    values = {
      value = "true"
    }
  }
  assert {
    condition     = module.claude_remote_control.app_count == 1
    error_message = "module.claude_remote_control's coder_app.claude_code must be created when enable_claude_code=true"
  }
  assert {
    condition     = strcontains(coder_script.startup.script, "claude --remote-control")
    error_message = "startup script must actually launch claude --remote-control"
  }
  assert {
    condition     = strcontains(coder_script.startup.script, "SSH_AUTH_SOCK=/home/coder/.ssh-agent-relay/agent.sock /home/linuxbrew/.linuxbrew/bin/claude --remote-control")
    error_message = "remote control must start claude with the workspace SSH agent relay, so it can push to SSH remotes"
  }
  assert {
    condition     = !strcontains(coder_script.startup.script, "--dangerously-skip-permissions")
    error_message = "skip-permissions flag must not appear unless claude_code_skip_permissions is also set"
  }
}

run "claude_code_enabled_skip_permissions" {
  command = plan
  override_data {
    target = module.claude_remote_control.data.coder_parameter.enable_claude_code[0]
    values = {
      value = "true"
    }
  }
  override_data {
    target = module.claude_remote_control.data.coder_parameter.claude_code_skip_permissions[0]
    values = {
      value = "true"
    }
  }
  assert {
    condition     = strcontains(coder_script.startup.script, "--dangerously-skip-permissions")
    error_message = "skip-permissions flag should appear in the generated command when claude_code_skip_permissions=true"
  }
}

run "user_startup_hook" {
  command = plan
  assert {
    condition     = strcontains(coder_script.startup.script, "nohup setsid ~/.coder-startup.sh")
    error_message = "startup script must run the optional ~/.coder-startup.sh user hook, detached"
  }
  assert {
    condition     = strcontains(coder_script.startup.script, "nohup setsid /usr/local/bin/install-homebrew-packages")
    error_message = "startup script must bring the Homebrew volume up to date with the image, detached"
  }
}

run "ssh_agent_relay" {
  command = plan
  assert {
    condition     = strcontains(coder_script.startup.script, "api/v2/workspaceagents/me/gitsshkey")
    error_message = "startup script must load the Coder SSH key into an ssh-agent"
  }
  assert {
    condition     = strcontains(coder_script.startup.script, "--ssh-agent-upstream=\"$SSH_RELAY_DIR/agent.sock\"")
    error_message = "startup script must point DDEV's ssh_agent_upstream at the relay socket"
  }
}

run "claude_runner_disabled_by_default" {
  command = plan
  assert {
    condition     = strcontains(coder_script.startup.script, "CLAUDE_RUNNER_ENABLED=\"false\"")
    error_message = "the Claude Code self-hosted runner must be off unless enable_claude_runner=true"
  }
}

run "claude_runner_enabled" {
  command = plan
  override_data {
    target = module.claude_self_hosted_runner.data.coder_parameter.enable_claude_runner[0]
    values = {
      value = "true"
    }
  }
  override_data {
    target = module.claude_self_hosted_runner.data.coder_parameter.claude_runner_capacity[0]
    values = {
      value = "3"
    }
  }
  assert {
    condition     = strcontains(coder_script.startup.script, "CLAUDE_RUNNER_ENABLED=\"true\"")
    error_message = "startup script must start the runner when enable_claude_runner=true"
  }
  assert {
    condition     = strcontains(coder_script.startup.script, "CLAUDE_REMOTE_CONTROL_ENABLED=\"false\"")
    error_message = "the runner must see remote control as off when enable_claude_code=false"
  }
  assert {
    condition     = strcontains(coder_script.startup.script, "seq 2 3")
    error_message = "startup script must start one runner per claude_runner_capacity"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > ~/.local/bin/claude-runner-loop", coder_script.startup.script)[0]), "--capacity 1")
    error_message = "each runner must use --capacity 1, which --use-anthropic-git-proxy requires"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d >> ~/.ssh/known_hosts", coder_script.startup.script)[0]), "github.com ssh-ed25519 ")
    error_message = "startup script must add GitHub's host keys to known_hosts, or SSH pushes from sessions fail host key verification"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d \\| sudo tee /etc/claude-code/managed-settings.d/coder-runner.json", coder_script.startup.script)[0]), "claude-checkout-check /home/coder/workspace")
    error_message = "startup script must install the SessionStart hook that reports a checkout left dirty by an earlier session"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > ~/.local/bin/claude-runner-loop", coder_script.startup.script)[0]), "export SSH_AUTH_SOCK=\"$HOME/.ssh-agent-relay/agent.sock\"")
    error_message = "runner sessions must get the workspace SSH agent relay, so they can push to SSH remotes"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > ~/.local/bin/claude-runner-loop", coder_script.startup.script)[0]), "--hooks-dir \"$hooks\"")
    error_message = "each runner must get a hooks dir whose post-session hook sweeps its checkouts"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > ~/.local/bin/claude-runner-loop", coder_script.startup.script)[0]), "*\" (deleted)\")")
    error_message = "the runner loop must restart an idle runner whose executable an upgrade deleted, or its next session fails with ENOENT"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d \\| sudo tee /etc/claude-code/managed-settings.d/coder-runner.json", coder_script.startup.script)[0]), "/home/coder/.local/bin/claude-session-identity")
    error_message = "startup script must install the SessionStart hook that sets the commit identity to the session's GitHub account"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > ~/.local/bin/claude-session-identity", coder_script.startup.script)[0]), "CLAUDE_ENV_FILE")
    error_message = "startup script must install claude-session-identity"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > ~/.claude-runner/README.md", coder_script.startup.script)[0]), "~/.claude-runner/environment-secret")
    error_message = "startup script must create ~/.claude-runner with a README that says where to save the secret"
  }
  assert {
    condition     = strcontains(coder_script.startup.script, "base64 -d > ~/.local/bin/claude-runner-sweep")
    error_message = "startup script must install claude-runner-sweep"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d \\| sudo tee /etc/claude-code/managed-settings.d/coder-runner.json", coder_script.startup.script)[0]), "\"matcher\":\"startup|resume\"")
    error_message = "the SessionStart hook must not run on compact or clear, when the changes are the session's own"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d \\| sudo tee /etc/claude-code/managed-settings.d/coder-runner.json", coder_script.startup.script)[0]), "/home/coder/.local/bin/claude-shared-docker-guard")
    error_message = "startup script must install the PreToolUse hook that asks before a command affecting every container on the shared Docker daemon"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > ~/.local/bin/claude-shared-docker-guard", coder_script.startup.script)[0]), "permissionDecision")
    error_message = "startup script must install claude-shared-docker-guard"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > ~/.local/bin/claude-runner-loop", coder_script.startup.script)[0]), "export DDEV_XDG_CONFIG_HOME=\"$HOME/.claude-runner/ddev-config/runner-$n\"")
    error_message = "each runner's sessions must get their own DDEV global directory"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > ~/.local/bin/claude-runner-loop", coder_script.startup.script)[0]), "claude-runner-ddev-seed\" %q")
    error_message = "the post-session hook must reset the runner's DDEV global directory from ~/.ddev"
  }
  assert {
    condition     = strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > ~/.local/bin/claude-runner-ddev-seed", coder_script.startup.script)[0]), "global_config.yaml")
    error_message = "startup script must install claude-runner-ddev-seed"
  }
}

run "claude_runner_refuses_alongside_remote_control" {
  command = plan
  override_data {
    target = module.claude_self_hosted_runner.data.coder_parameter.enable_claude_runner[0]
    values = {
      value = "true"
    }
  }
  override_data {
    target = module.claude_remote_control.data.coder_parameter.enable_claude_code[0]
    values = {
      value = "true"
    }
  }
  assert {
    condition     = strcontains(coder_script.startup.script, "CLAUDE_REMOTE_CONTROL_ENABLED=\"true\"")
    error_message = "the runner snippet must know remote control is on, so it refuses to start"
  }
}

run "dotfiles_run_after_startup" {
  command = plan

  assert {
    condition     = contains(data.coder_script_order.dotfiles.rule[0].after, "coder_script.startup") && contains(data.coder_script_order.dotfiles.rule[0].run, "module.dotfiles")
    error_message = "dotfiles must be ordered after the startup script, which writes the same files"
  }

  assert {
    condition     = data.coder_script_order.dotfiles.rule[0].requires == "completion"
    error_message = "dotfiles must still apply when the startup script fails"
  }

  assert {
    condition     = contains(data.coder_script_order.dotfiles.rule[1].run, "coder_script.dotfiles_merge") && contains(data.coder_script_order.dotfiles.rule[1].after, "module.dotfiles") && data.coder_script_order.dotfiles.rule[1].requires == "completion"
    error_message = "the merge must run after dotfiles, even when they fail"
  }

  assert {
    condition     = strcontains(coder_script.startup.script, "trap _save_dotfiles_base EXIT")
    error_message = "the startup script must save the files that the merge restores"
  }
}
