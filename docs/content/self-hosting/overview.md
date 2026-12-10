# Self-Hosting

The rest of these docs describe the hosted service at coder.ddev.com. This section is for people who run the coder-ddev templates on their own [Coder](https://coder.com) server, and for the people who operate coder.ddev.com.

## What you run

- A **Coder v2 server** with a wildcard domain for workspace app URLs.
- One or more **Docker hosts with [Sysbox](https://github.com/nestybox/sysbox)**, so each workspace can run its own Docker daemon without privileged containers.
- The **workspace image** built from [`image/Dockerfile`](https://github.com/ddev/coder-ddev/tree/main/image), published as [`ddev/coder-ddev`](https://hub.docker.com/r/ddev/coder-ddev) on Docker Hub. You can use the published image or build your own.
- One or more of the **templates** in the repository: [`freeform`](https://github.com/ddev/coder-ddev/tree/main/freeform), [`drupal-core`](https://github.com/ddev/coder-ddev/tree/main/drupal-core) and [`drupal-contrib`](https://github.com/ddev/coder-ddev/tree/main/drupal-contrib).

```text
Coder server ── authentication, templates, workspace orchestration
     │
     ▼
Docker host (sysbox-runc)
  └─ workspace container (one per workspace)
       ├─ Docker daemon ── DDEV containers (web, db, router, add-ons)
       ├─ VS Code for Web, Coder agent
       └─ /home/coder (persistent, from /coder-workspaces/<owner>-<workspace> on the host)
```

## What to read, in order

1. [Server setup](server-setup.md): install Docker, Sysbox, PostgreSQL and Coder on a fresh host, then the optional extras (registry mirror, Drupal core seed cache, notifications, idle cleanup). It is written from the coder.ddev.com setup, so hosting provider, DNS and monitoring steps are examples; skip what you don't need. If you already run Coder, read the Docker, Sysbox and "Allow Coder to delete workspace directories" steps.
2. [Operations](operations-guide.md): push the templates, use or build the image, release new versions, roll back, back up, and keep disk space under control.
3. [User management](user-management.md): roles, restricting sign-up to GitHub organizations, tokens and offboarding.
4. [Troubleshooting](troubleshooting.md): server-side problems, debugging tools and recovery.

## Template variables

Settings that users can't change are Terraform variables, set when the template is pushed. The `make push-template-*` targets set `image_version`, `workspace_image_registry` and, for `drupal-core`, `cache_path`; the others keep their defaults unless you pass `--variable name=value` to `coder templates push` yourself. See [Push the templates](operations-guide.md#push-the-templates).

| Variable                                    | Default                           | Description                                                                                         |
| ------------------------------------------- | --------------------------------- | --------------------------------------------------------------------------------------------------- |
| `workspace_image_registry`                  | `index.docker.io/ddev/coder-ddev` | Registry and repository of the workspace image, without a tag                                       |
| `image_version`                             | `v0.1`                            | Image tag; the Makefile passes the contents of the root `VERSION` file                              |
| `cpu`                                       | `4` (`drupal-core`: `6`)          | CPU weight of each workspace, applied as Docker CPU shares (`cpu × 1024`), not a hard limit          |
| `memory`                                    | `8`                               | Memory limit in GB for each workspace                                                               |
| `docker_gid`                                | `988`                             | GID of the `docker` group                                                                           |
| `docker_host`                               | `unix:///var/run/docker.sock`     | Docker socket on the host that runs the workspace containers                                        |
| `docker_registry_mirror`                    | (auto-detect)                     | Registry mirror for the workspaces' Docker daemons; when empty, `http://<coder-host>:5000` is used if it answers |
| `registry_username`, `registry_password`    | (empty)                           | Credentials for pulling the workspace image from a private registry                                  |
| `cache_path`                                | (empty)                           | `drupal-core` only: host path of the Drupal core seed cache (see [Server setup](server-setup.md)) |
| `github_token`                              | (empty)                           | `drupal-core` and `drupal-contrib` only: GitHub token for Composer, to avoid GitHub rate limits        |
| `enable_adminer`                            | `false`                           | `freeform` only: add an **Adminer** app button for each project                                      |

## Contributing

Developer and contributor guidance, including for AI agents, lives in the repository's [`AGENTS.md`](https://github.com/ddev/coder-ddev/blob/main/AGENTS.md). Changes are welcome as pull requests to [ddev/coder-ddev](https://github.com/ddev/coder-ddev).
