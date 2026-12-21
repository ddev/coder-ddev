data "coder_parameter" "enable_claude_runner" {
  count        = var.show_parameters ? 1 : 0
  name         = "enable_claude_runner"
  display_name = "Run a Claude Code self-hosted runner"
  description  = <<-EOT
    Start a Claude Code self-hosted runner on every workspace start, so sessions you start on claude.ai/code in that environment run in this workspace.

    **One-time setup:** create a self-hosted environment on claude.ai, then save its environment secret in the workspace as `~/.claude-runner/environment-secret` (mode 600). Until that file exists, the runner doesn't start and the startup log says why.

    **Use a workspace dedicated to the runner.** The runner deletes and rewrites `~/.gitconfig` and `~/.config/git` before every session. It can't be enabled together with Claude Code remote control.
  EOT

  type      = "bool"
  form_type = "switch"
  default   = "false"
  mutable   = true
  order     = var.parameter_order
}

# Coder preview does not reliably re-evaluate chained count conditions. Keep
# these fields conditional on agent selection, rather than the mode switch.
data "coder_parameter" "claude_runner_capacity" {
  count        = var.show_parameters ? 1 : 0
  name         = "claude_runner_capacity"
  display_name = "Claude Code runner: concurrent sessions"
  description  = "How many sessions this workspace hosts at once, one runner each. They share this workspace's Docker daemon and DDEV; a skill installed for them says how to avoid conflicts. Only takes effect when the runner is enabled."
  type         = "number"
  default      = "1"
  mutable      = true
  order        = var.parameter_order + 1
  validation {
    min = 1
    max = 4
  }
}

locals {
  # Accept booleans from the live form and string values from the provider.
  enabled     = try(tobool(data.coder_parameter.enable_claude_runner[0].value), false)
  capacity    = try(tonumber(data.coder_parameter.claude_runner_capacity[0].value), 1)
  secret_file = "/home/coder/.claude-runner/environment-secret"

  loop_script = templatefile("${path.module}/files/claude-runner-loop.sh.tftpl", {
    secret_file = local.secret_file
    base_dir    = var.base_dir
  })

  # A drop-in in /etc/claude-code/managed-settings.d, which every session
  # reads, including the ones a runner starts with its own config directory.
  # Claude Code skips it when claude.ai delivers server-managed settings.
  managed_settings = jsonencode({
    permissions = {
      # gh-read refuses anything that writes; see files/gh-read.
      allow = ["Bash(gh-read:*)"]
    }
    hooks = {
      # Refuses Bash commands that print a credential, and asks before ones
      # that affect every session's containers; see the scripts.
      PreToolUse = [{
        matcher = "Bash"
        hooks = [
          {
            type    = "command"
            command = "/home/coder/.local/bin/claude-deny-token-commands"
          },
          {
            # Asks the user before a command that hits every container on
            # the shared Docker daemon; see the script.
            type    = "command"
            command = "/home/coder/.local/bin/claude-shared-docker-guard"
          },
        ]
      }]
      SessionStart = [{
        # Not "compact" or "clear": by then the changes are the session's own.
        matcher = "startup|resume"
        hooks = [
          {
            type    = "command"
            command = "/home/coder/.local/bin/claude-checkout-check ${var.base_dir}"
          },
          {
            # Commits name the GitHub account of whoever started the session.
            type    = "command"
            command = "/home/coder/.local/bin/claude-session-identity"
          },
        ]
      }]
    }
  })
}
