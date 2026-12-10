# Comparison to Local DDEV

DDEV in a workspace is the same DDEV you run on your own computer: the same commands, the same `.ddev/config.yaml`, the same add-ons. This page lists what is different and what to do about it.

## At a glance

|                     | Local DDEV                                   | DDEV in a workspace                                                    |
| ------------------- | -------------------------------------------- | ---------------------------------------------------------------------- |
| Docker              | Docker Desktop, OrbStack, Docker Engine, …   | A Docker daemon of its own in each workspace (Docker-in-Docker with Sysbox) |
| Site URLs           | `https://<project>.ddev.site`                | `https://<project>--<workspace>--<username>.coder.ddev.com`            |
| Who can open a site | Your computer (and your LAN, if you set it up) | Only you, after signing in to coder.ddev.com, unless you turn on public sharing |
| Editor              | Anything on your computer                    | VS Code for Web, or a desktop editor over SSH                          |
| Files               | Your local disk                              | The workspace's disk; copy files with `scp`, `rsync` or drag and drop  |
| Setup               | Install Docker and DDEV                      | Nothing to install; a browser is enough                                |
| Offline             | Works                                        | Needs an internet connection                                           |

## URLs

`*.ddev.site` names resolve to `127.0.0.1`, which means your own computer, not the workspace. In a workspace, each site gets a `coder.ddev.com` URL instead.

- In a freeform workspace, run `ddev coder-setup` once per project. After that, `ddev launch`, `ddev describe` and `ddev list` show the `coder.ddev.com` URLs. See [Your first project](../freeform/first-project.md).
- Applications that store their own base URL (WordPress, for example) need it set to the `coder.ddev.com` URL. See [the WordPress recipe](../freeform/recipes.md#wordpress).
- Inside the workspace, `https://<project>.ddev.site` still reaches the site directly. Scripts, `curl` and tests running in the workspace can use it.
- Additional hostnames (`additional_hostnames`, `additional_fqdns`) don't get workspace URLs. See [Projects with several hostnames](../freeform/multiple-projects.md#projects-with-several-hostnames).
- Dev servers such as Vite need to know their public hostname. See [Front-end dev servers](../freeform/recipes.md#front-end-dev-servers-vite-and-friends) and [URL and routing patterns](coder-url-patterns.md).

The full URL scheme is in [URL and routing patterns](coder-url-patterns.md).

## Project configuration

Your existing `.ddev/config.yaml` works as it is. You don't need workspace-specific settings in it, and you don't need to commit anything for the workspace:

- `ddev coder-setup` writes `.ddev/config.coder.yaml` and adds it to your global Git ignore list, so it stays out of your repository.
- Router ports, `use_dns_when_possible` and similar local settings have no effect in a workspace; the workspace configures DDEV's global settings itself.
- In freeform workspaces, the DDEV project name must be one of the workspace's **DDEV project names**. See [Creating a freeform workspace](../freeform/create.md#ddev-project-names).

## Databases and files

Database commands work the same: `ddev import-db`, `ddev export-db`, `ddev snapshot`, `ddev mysql`. To get a dump into the workspace, upload it first; see [Copying files](../workspaces/editors-and-ssh.md#copying-files).

To use a desktop database client, forward the database port to your computer with `coder port-forward`. See [Database tools](../freeform/services.md#database-tools).

## SSH keys

Git in the workspace uses an SSH key that Coder creates for your account; add it to your Git host once. DDEV's containers can use it too, so `ddev composer install` with private repositories works without `ddev auth ssh`. If you forward your own SSH agent (desktop VS Code, `coder ssh -A`), your local keys are used instead. See [Git and SSH keys](../workspaces/editors-and-ssh.md#git-and-ssh-keys).

## What persists

Your home directory, DDEV databases and Docker images survive stopping the workspace. Running projects, `/tmp` and system packages installed with `apt-get` don't. Workspaces that go unused are deleted after a warning email, so keep your work in Git. See [Workspace lifecycle](../workspaces/lifecycle.md).

## Performance

A workspace runs on a server, not your laptop, so it doesn't use your computer's CPU, memory or battery. All projects in one workspace share that workspace's CPU, memory and disk; stop projects you aren't using.

Editing in VS Code for Web or over SSH adds network round trips to typing and file browsing. Commands that run in the workspace (Composer, npm, tests) don't go over your network connection.

## When to use which

**Use a workspace** to start without installing anything, to work from a computer that can't run Docker well, to try a framework or a drupal.org issue in a few minutes, to work on a project that needs more resources than your computer has, or to let [Claude Code](../workspaces/ai-tools.md) work in an environment of its own.

**Use local DDEV** to work offline, for the lowest editor latency, or when a project depends on things on your local network.

You can use both on the same project. Keep the project in Git, and the same `.ddev/` configuration works in both places.
