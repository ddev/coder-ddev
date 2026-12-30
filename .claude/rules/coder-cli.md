---
paths:
  - "docs/**"
  - ".github/workflows/**"
  - "**/*.sh"
  - "scripts/**"
  - "Makefile"
  - "README.md"
---

# Coder CLI commands and scripts

## Commands to check

When writing or reviewing `coder` CLI commands in documentation, **always verify against the actual CLI** (`coder <subcommand> --help`) and the [Coder CLI reference docs](https://coder.com/docs/reference/cli). Common past mistakes to avoid:

- `coder delete` takes only **one** workspace argument — use a `for` loop for multiple
- `coder stop` / `coder start` take only **one** workspace argument
- `coder scp` does **not exist** — use `scp` after `coder config-ssh`
- `coder templates show` does **not exist** — use `coder templates list -o json | jq ...`
- `coder publickey` has no `add`/`list`/`remove` subcommands — it only outputs your key
- `coder list` has no `--user` flag — use `--search "owner:<username>"` with `-a`
- `coder tokens` uses `remove` not `revoke`; `create` takes `--name`, not a positional arg
- `coder templates list` has no `--organization` or `--org` flag — it lists the templates of every organization
- `coder sharing add` takes `--user <username>:<role>`, with the role `use` (the default) or `admin`
- `coder update <ws> --parameter X=Y` and `coder restart <ws> --parameter X=Y` **silently ignore** the parameter unless `--always-prompt` is also passed, and `update` may skip the rebuild if the template version hasn't changed. With `--always-prompt`, pass every *mutable* parameter, because with `--use-parameter-defaults` a missing one falls back to the template default, not the workspace's current value. Omit every *immutable* parameter (e.g. drupal-contrib's `project_name`), because `--always-prompt` errors on it even with its current value.
- `coder create`/`coder update`/`coder restart --parameter name=value` **splits the value on commas**, so a value such as freeform's `project_names="a,b"` fails with `unable to parse rich parameters`. Use `--rich-parameter-file <yaml>` for a value with a comma.

## Server scripts

- `scripts/coder-delete-workspace-dir.sh` - Sudo wrapper for workspace host dir cleanup (must be installed on server)
- `scripts/cleanup-deleted-workspaces.sh` - Manual cleanup for orphaned workspace dirs/volumes
- `scripts/workspace-lifecycle-cleanup.sh` - Notifies then deletes idle workspaces; runs via systemd timer on coder.ddev.com (production only, see `scripts/workspace-lifecycle-cleanup.service`/`.timer`, must be installed on server)
