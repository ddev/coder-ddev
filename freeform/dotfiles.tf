# Optional user dotfiles, via Coder's registry module. It declares the
# dotfiles_uri and dotfiles_branch parameters and does nothing while the URL is
# empty.
module "dotfiles" {
  source                = "registry.coder.com/coder/dotfiles/coder"
  version               = "~> 1.4"
  agent_id              = coder_agent.main.id
  coder_parameter_order = 110
}

# Not the module's post_clone_script: that is skipped when `coder dotfiles` fails,
# which it does for a repository with .config and no install script.
resource "coder_script" "dotfiles_merge" {
  agent_id     = coder_agent.main.id
  display_name = "Dotfiles Merge"
  icon         = "/icon/dotfiles.svg"
  run_on_start = true
  script       = file("${path.module}/dotfiles-merge.sh")
}

# Coder runs start scripts in parallel by default, and the startup script writes
# the same files (~/.bashrc, ~/.gitconfig) that dotfiles replace. Dotfiles go
# last so that a slow or stuck repository can't hold up Docker and DDEV, and
# with "completion" so that they still apply when workspace setup fails.
# Needs Coder 2.39; older servers ignore this and run them all at once.
data "coder_script_order" "dotfiles" {
  rule {
    phase    = "start"
    run      = ["module.dotfiles"]
    after    = ["coder_script.startup"]
    requires = "completion"
  }
  rule {
    phase    = "start"
    run      = ["coder_script.dotfiles_merge"]
    after    = ["module.dotfiles"]
    requires = "completion"
  }
}
