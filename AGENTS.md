# AGENTS.md

Guidance for AI agents working on the coder-ddev codebase. Claude Code reads
this file directly; there is no `CLAUDE.md`.

DDEV's [organization-wide patterns](https://raw.githubusercontent.com/ddev/.github/main/AGENTS.md)
(boundaries, writing style, branches, commits, PRs and issues) apply here too.
This file **wins where they differ**. Fetch GitHub files through
`raw.githubusercontent.com`, not `github.com/.../blob/...` pages, which wrap
the file in markup.

## Where the rest of the guidance lives

Read the file that matches what you are doing. Claude Code loads a rule on its
own only when you read or edit a file it covers, so open `coder-cli.md`
yourself before you run a `coder` command. Other agents should open all of
them directly.

| Working on | Read |
| --- | --- |
| Templates, `modules/`, `shared/`, or a template parameter | `.claude/rules/terraform.md` |
| `image/`, `ddev launch`, or `VERSION` | `.claude/rules/image.md` |
| The docs sites or `README.md` | `.claude/rules/docs.md` |
| Any `coder` command that you run or write, or a script in `scripts/` | `.claude/rules/coder-cli.md` |

## Claude Code automation

`.claude/settings.json` applies only to Claude Code; other agents follow the
rules below by hand. With it, `git push` and every publishing command below
ask for approval every time, in every permission mode, but not when a script
runs them. `git push` with `--force` or `--no-verify`, `docker push`, and
commands that print a token are denied.

## Overview

This project provides a Coder v2+ template for DDEV-based development environments using Docker-in-Docker via Sysbox runtime. It creates isolated workspaces with full Docker daemon support for running DDEV projects.

**Note:** User-facing documentation lives in `docs/content/` and is published to https://docs.coder.ddev.com. This file focuses on developer/contributor guidance.

## DDEV Command Gotchas

- `ddev composer create` is **obsolete** — always use `ddev composer create-project <package> .` (note the trailing `.` for current directory)
- Do **not** pin packages to `:dev-main` (e.g. `package:dev-main`) — omit the version constraint and let Composer resolve it

## Template Architecture Overview

Three workspace templates exist, each with a distinct routing model (`ci-lock` is only a mutex for CI):

| Template             | Web port | Routing model                                         |
| -------------------- | -------- | ----------------------------------------------------- |
| `drupal-core`        | 80       | Direct bind, no ddev-router                           |
| `drupal-contrib`     | 8080     | Direct bind, no ddev-router                           |
| `freeform`           | 8080     | ddev-router sends each request to its project by Host header, so several projects can run at once |

## Tool Preferences

- Use `jq` (not `python3 -m json.tool`) for JSON pretty-printing and querying
- For `git commit -m` and `gh pr create --body`, write the message to a file first (e.g. under the scratchpad directory) and pass it via `git commit -F <file>` / `gh pr create --body-file <file>`, rather than inlining a heredoc on the command line. Write the file with the editor tool, not a shell command. Inside a double-quoted string, such as `bash -c "..."`, backticks and `$(...)` run the command they quote. A commit message that quoted `coder external-auth access-token github` that way once pushed the owner's GitHub token to this repository, and GitHub revoked it.
- Never run a command that prints a credential (`coder external-auth access-token`, `gh auth token`, `git credential fill`), even to check that one exists. Runner sessions refuse these commands through a hook (`modules/claude-self-hosted-runner/files/claude-deny-token-commands`).

## Before Pushing / Pre-push Checklist

- **When a template's user-facing behavior changes** (parameters, app buttons, URLs, `ddev coder-setup`/`coder-routes`/`launch`), update the matching page in `docs/content/` in the same PR — especially `docs/content/freeform/create.md` for freeform parameters.
- **After a change in `docs/` or `mkdocs.yml`,** run `make docs-check`. **After adding, renaming or removing a template parameter,** run `make check-doc-params`.

For a change in a template, `ci-lock/`, `modules/` or `shared/`, run these before pushing:

```bash
# Terraform formatting (CI runs terraform fmt -check -recursive)
terraform fmt -recursive

# Vendor shared assets, then validate + test every template
make validate
make test-templates
```

Run `terraform fmt` from the repository root. Don't run `terraform validate` or
`terraform test` in a template directory: they check whatever copies of the
shared files are there, and miss that they are out of date. The `make` targets
sync the copies first.

## Running commands in a workspace

After `coder config-ssh --yes`, a workspace is the SSH host
`<workspace>.coder`. For more than one simple command, write a script, copy it
with `scp`, and run `ssh <workspace>.coder bash /tmp/script.sh`.
`coder ssh -- ...` and piped heredocs allocate a PTY, which causes prompts and
stalled pipes. In GitHub Actions, put such a script in the template's
`scripts/` directory instead of using `bash -c "..."`. To run one command in a
directory, use `coder ssh <workspace> -- env -C <dir> <command>`.

## Commands

`make help` lists every target, and `coder --help` and `ddev help` the rest. Not obvious from those:

- **Publishing needs the user's approval each time.** `make push`, `make build-and-push*`, `make deploy-*`, `make push-staging`, `make push-template-*`, `make push-all-templates`, `make archive-inactive-versions`, `coder templates push` and `gh workflow run push-image.yml` change Docker Hub or a live Coder server.
- When only HCL changed, `make push-template-<name>` is enough: it builds no image.
- For a new image, change the root `VERSION` file. A maintainer then starts the `push-image.yml` workflow by hand. It builds and pushes only the image, so the templates are pushed afterwards, with `make push-template-<name>`.
- `coder templates delete` works only after the template's workspaces are deleted.

## Project Conventions

### Minimalist Philosophy
- **Few bundled dev tools** - The image has Claude Code and the tools in `image/homebrew-packages`. Avoid adding other AI agents, custom shells, or opinionated tooling
- **Project setup** - `freeform` clones nothing; users add their own projects. `drupal-core` and `drupal-contrib` clone a project and set it up
- **Standard paths** - Always use `/home/coder` as workspace home

### Git Workflow

**Commit locally; push only with approval.** Committing, branching, and
amending local commits are expected. Push a branch only after the user
approves that push, never to `main`, and never with `--delete` or
`--no-verify`. Force-push only the task's own branch, with
`--force-with-lease`, not `--force`, and say in the approval request that the
push rewrites the branch. When the user has not approved a push, finish at the
commit, report which commits are unpushed, and say the next step needs the
maintainer to push.

Name branches `YYYYMMDD_<username>_<short_description>`, for example
`20250108_rfay_fix_networking`. Create one from upstream rather than from a
possibly-stale local `main`, and compare against the same base:

```bash
git fetch upstream && git checkout -b <branch_name> upstream/main --no-track
git diff upstream/main...HEAD
```

If there is no `upstream` remote, fetch `origin` and use `origin/main`.
Keep an existing task branch and preserve the user's uncommitted changes.

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/):
`<type>[optional scope][optional !]: <description>[, fixes #<issue>]`, where
type is one of `build`, `chore`, `ci`, `docs`, `feat`, `fix`, `perf`,
`refactor`, `style`, or `test`. Write a commit message, PR, or issue with the
`/ddev:commit` skill from [ddev/agent-skills](https://github.com/ddev/agent-skills).
Install it in Claude Code with
`claude plugin install ddev --marketplace ddev/agent-skills`. Without it,
follow the organization patterns linked above.

## Debugging

Logs, known problems and their fixes are in `docs/content/self-hosting/troubleshooting.md`.
