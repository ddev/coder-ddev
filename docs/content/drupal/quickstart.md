# Drupal Contribution

The **drupal-core** and **drupal-contrib** templates set up a Drupal contribution environment for you: the Git checkout, an installed site with Drush, and the issue fork branch if you choose one. When the workspace finishes starting, you can edit code and see the changes in the running site right away.

For a Drupal *site* that isn't core or contrib development, use a [freeform workspace](../freeform/recipes.md#drupal-site) instead.

## 1. Sign in

Sign in at [coder.ddev.com](https://coder.ddev.com/login) with GitHub. Your account needs [access](../getting-started/access.md).

## 2. Create a workspace

Pick one of the two guided forms:

<div class="grid cards" markdown>

- **Drupal issue picker** (recommended)

    ---

    Paste a drupal.org issue or project. The picker works out whether it's core or contrib, lists the issue fork's branches, and creates a workspace with that branch checked out.

    [Drupal issue picker](https://start.coder.ddev.com/drupal-issue){ .md-button .md-button--primary }

- **Drupal core**

    ---

    A clean Drupal core checkout of the 10.x, 11.x or main (12.x) branch, with no issue fork.

    [Guided Drupal core](https://start.coder.ddev.com/drupal-core){ .md-button }

</div>

Choose the Drupal version and install profile on the form, then click through to Coder. Coder may ask you to confirm before it creates the workspace.

!!! tip "Start over on the form instead of editing settings in Coder"
    If you cancel at the confirmation, Coder shows the template's settings form, filled in from the picker. Changing values there can give an inconsistent workspace; go back to the picker instead.

The workspace page shows the startup log. Setup clones the code, installs dependencies and installs Drupal, which takes a few minutes.

## 3. Open the site and the editor

When setup is done, use the buttons on the workspace page:

- **Drupal Site** opens the installed site. Log in with `admin` / `admin`, or run `ddev launch` in a terminal to get a one-time login link.
- **VS Code** opens VS Code for Web in the project directory. Open a terminal with **Terminal → New Terminal**.
- **Mailpit** shows email the site sends.

!!! warning "Change the admin password before sharing"
    The **Public Sharing** setting makes the Drupal site reachable by anyone with the link. If you turn it on, change the `admin` password first.

## Where the code is

=== "Drupal core"

    ```text
    ~/drupal-core/           # Drupal core Git clone; edit files here
    ├── core/                # Drupal core source
    ├── index.php
    ├── .ddev/               # DDEV configuration
    └── composer.local.json  # Local dependencies (Drush, dev modules)
    ```

    The layout comes from the [`ddev-drupal-dev`](https://github.com/amateescu/ddev-drupal-dev) add-on. Its documentation explains the workflow and the commands it adds.

=== "Contrib module or theme"

    ```text
    ~/<project>/             # The project's Git clone; edit files here
    ├── web/                 # Drupal docroot, built by Composer
    │   └── core/            # Drupal core
    ├── .ddev/               # DDEV configuration
    └── composer.json        # The project's own dependencies
    ```

    The layout comes from the [`ddev-drupal-contrib`](https://github.com/ddev/ddev-drupal-contrib) add-on. Its documentation explains the commands it adds, such as `ddev poser` and `ddev symlink-project`.

## Common commands

Run these in a VS Code terminal, or over SSH with `coder ssh <workspace>` (see [Using the Coder CLI](../workspaces/coder-cli.md)):

```bash
ddev launch                  # site URL and a one-time login link
ddev drush cr                # clear caches
ddev logs                    # web container logs
ddev ssh                     # shell in the web container
```

Drupal core workspaces (from `ddev-drupal-dev`):

```bash
ddev phpunit core/modules/node     # run tests; add --db=sqlite|mysql|pgsql to pick a database
ddev add-module token              # clone a contrib module for development
```

Contrib workspaces (from `ddev-drupal-contrib`):

```bash
ddev phpunit                 # run the project's tests
ddev phpcs                   # check coding standards
ddev phpstan                 # static analysis
```

## Working on an issue

When the workspace was created from an issue, the issue fork's branch is checked out and the issue is linked in three places:

- the **issue_url** item on the workspace page,
- `~/WELCOME.txt`, which also shows in every new terminal,
- the site name, for Drupal core workspaces (`#NNNNN: issue title`).

### Push your changes

The setup adds the issue fork as a Git remote: `issue` in Drupal core workspaces, and `issue-<issue number>` in contrib workspaces. Run `git remote -v` to see it.

The remote uses an HTTPS URL, which can fetch but not push without a drupal.org token. To push over SSH instead:

1. Add your workspace's SSH key to your drupal.org account (see [Git and SSH keys](../workspaces/editors-and-ssh.md#git-and-ssh-keys)).
2. On the drupal.org issue, click **Get push access** if you haven't already.
3. Point the remote's push URL at SSH and push:

    ```bash
    cd ~/drupal-core   # or ~/<project>
    git remote set-url --push issue git@git.drupal.org:issue/drupal-NNNNN.git
    git push issue HEAD
    ```

    In a contrib workspace, the remote is `issue-NNNNN` and the URL is `git@git.drupal.org:issue/<project>-NNNNN.git`.

Then open or update the merge request from the issue fork on git.drupalcode.org.

### Start from a workspace without an issue fork

In a clean core or contrib workspace, create the issue fork on the drupal.org issue first, then add it as a remote:

```bash
cd ~/drupal-core
git remote add issue git@git.drupal.org:issue/drupal-NNNNN.git
git checkout -b NNNNN-short-description
# ...make changes and commit...
git push issue HEAD
```

`git push` prints a link for creating the merge request.

## Stopping and starting

Stopping the workspace keeps your code, database and installed site. When you start it again, the workspace starts DDEV for you and doesn't reinstall anything. See [Workspace lifecycle](../workspaces/lifecycle.md) for what persists and when idle workspaces are deleted.

## Troubleshooting

If the site doesn't come up, check how setup went:

```bash
cat ~/SETUP_STATUS.txt          # summary of each setup step
tail -50 /tmp/drupal-setup.log  # full setup log
ddev describe                   # project status and URLs
```

See also [Troubleshooting](../workspaces/troubleshooting.md), the [Drupal contribution guide](https://www.drupal.org/contribute/development) and the [DDEV documentation](https://docs.ddev.com/).
