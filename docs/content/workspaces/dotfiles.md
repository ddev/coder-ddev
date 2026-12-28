# Dotfiles

If you keep your shell, Git and editor settings in a [dotfiles repository](https://dotfiles.github.io), every template can apply it to your workspace each time it starts.

## Set it up

1. When you create a workspace, enter the repository's URL in **Dotfiles URL**. For an existing workspace, first update it to the latest template version if **Update** is offered; the field is missing until then. Then open **Settings → Parameters**, enter the URL, then restart the workspace.
2. To use a branch other than the default one, enter it in **Dotfiles Branch**.

For a private repository, use its SSH URL, such as `git@github.com:you/dotfiles.git`, and [add your Coder SSH key](editors-and-ssh.md#git-and-ssh-keys) to your Git host first.

## What happens on start

After the workspace's own setup finishes, it clones the repository to `~/.config/coderv2/dotfiles`, or pulls the latest commits. Then:

- **If the repository has an install script** in its top directory, such as `install.sh`, `bootstrap.sh` or `setup.sh`, the workspace runs it and does nothing else. The script must be executable, and safe to run more than once.
- **Otherwise**, it links each file and directory in the top directory whose name starts with a dot into your home directory. It skips names that start with `.git`, except `.gitconfig`. An existing file is kept with `.bak` added to its name.

`.bashrc`, `.bash_profile`, `.profile` and `.gitconfig` are loaded from the workspace's own copies instead of replacing them, because the workspace keeps its settings there too. Yours are loaded last, so they win.

Bash login shells never read `.profile` here, because the workspace always has a `.bash_profile`. Put those settings in `.bash_profile` or `.bashrc`.

!!! warning "Don't keep `.ssh` in the repository without an install script"
    On a new workspace, `~/.ssh` becomes a link into the clone. `known_hosts` and any private key you create are then written there, where you could commit and push them by accident. Use an install script that copies or links only the files you want, such as `~/.ssh/config`.

!!! note "Directories such as `.config` need an install script"
    The workspace can't link a directory over one that already has files in it, such as `.config`, `.vscode` or `.ddev`. It stops there, the remaining files aren't linked, and Coder marks the workspace unhealthy on every start, although Docker and DDEV still work. Add an install script that copies or links the files you want.

If your repository contains a [`.coder-startup.sh`](lifecycle.md#running-things-automatically-on-start), it first runs on the second start, because dotfiles are applied after the startup hook.

## If it didn't work

Read `~/.dotfiles.log` in the workspace, or the **Dotfiles** log on the workspace page. A failure here doesn't affect Docker or DDEV.

To stop using dotfiles, clear **Dotfiles URL**, delete `~/.config/coderv2/dotfiles`, and restart the workspace. Links the workspace made to other files remain; delete those yourself.
