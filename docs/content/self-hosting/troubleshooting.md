# Troubleshooting

This page is for people who run their own Coder server with these templates. For problems inside a workspace, such as DDEV projects, app buttons and Git, see the user [Troubleshooting](../workspaces/troubleshooting.md) page.

## Where to look

Most problems show up in one of these logs.

| Log | Where |
| --- | --- |
| Build log (Terraform) and startup log | The workspace page in the dashboard, or `coder logs <workspace>` (`-f` to follow) |
| Coder server | `journalctl -u coder -f` on the server |
| Coder agent | `/tmp/coder-agent.log` inside the workspace |
| Startup script | `/tmp/coder-startup-script.log` inside the workspace |
| Docker daemon in the workspace | `/tmp/dockerd.log` inside the workspace |
| Drupal setup (`drupal-core`, `drupal-contrib`) | `/tmp/drupal-setup.log` inside the workspace |
| Workspace container | `docker logs coder-<workspace-id>` on the host |

Workspace containers are named `coder-<workspace-id>`, and their hostname is `<workspace>-<owner>`. To find a workspace's container on the host:

```bash
docker ps -a --filter name=^coder- --format '{{.Names}}' | \
  xargs docker inspect -f '{{.Name}} {{.Config.Hostname}} {{.State.Status}}'
```

`coder show <workspace>` shows a workspace's resources and agent status.

## Template push fails

Validate the templates from the repository root with `make`, not with `terraform` in a template directory. `make validate` first copies the shared modules and files into each template (`make sync-shared`), so it checks what will be pushed:

```bash
terraform fmt -recursive
make validate
make test-templates
```

To see more detail from a push, add the global `--verbose` flag:

```bash
coder templates push --directory freeform freeform --yes --verbose
```

## Workspace build fails

### Image pull fails

The build log shows an image pull error. On the host, check that the image and tag exist and can be pulled:

```bash
docker pull ddev/coder-ddev:$(cat VERSION)
```

The tag comes from the `image_version` template variable, which the Makefile sets from the `VERSION` file. If you use your own image or a private registry, check the `workspace_image_registry`, `registry_username` and `registry_password` variables. These are template variables, set when you push the template, not workspace parameters:

```bash
coder templates push --directory freeform freeform --yes \
  --variable image_version=$(cat VERSION) \
  --variable workspace_image_registry=registry.example.com/me/coder-ddev \
  --variable registry_username=myuser \
  --variable registry_password=mypassword
```

See [The workspace image](operations-guide.md#the-workspace-image).

### Sysbox errors

| Error | Cause and fix |
| --- | --- |
| `runtime "sysbox-runc" not found`, or `unknown or invalid runtime name: sysbox-runc` | Sysbox isn't installed on the host, or `/etc/docker/daemon.json` was overwritten after Sysbox was installed (the Sysbox installer adds its runtime there). See [Step 4 of the server setup](server-setup.md#step-4-install-sysbox). |
| `OCI runtime create failed: namespace {"time" ""} does not exist` | Docker 29 adds a time namespace, which Sysbox 0.6.x can't handle. Set `"features": {"time-namespaces": false}` in `/etc/docker/daemon.json` and restart Docker; see [Step 2](server-setup.md#step-2-install-docker). |

Check Sysbox on the host:

```bash
sysbox-runc --version
sudo systemctl status sysbox
docker info | grep -i runtimes   # lists sysbox-runc
```

### `initialize terraform: exit status 1`

The CLI sometimes prints only this when the server-side Terraform step fails. Open the build log on the workspace page, or run `coder logs <workspace>`, to see the real Terraform error.

### Deleting a workspace leaves its directory behind

The build log of the delete shows a `sudo` or permission error from `coder-delete-workspace-dir`. The `coder` service isn't allowed to run the cleanup script as root. Follow [Allow Coder to delete workspace directories](server-setup.md#allow-coder-to-delete-workspace-directories), then remove what's left with [orphaned workspace cleanup](operations-guide.md#orphaned-workspace-cleanup).

## Workspace doesn't start

### `sudo` fails after a host reboot

After the host reboots, workspaces that were running show `start_error`, and the startup log begins with `sudo: /usr/bin/sudo must be owned by uid 0 and have the setuid bit set`.

Docker restarted the container itself at boot, and Sysbox didn't redo its user-namespace ID mapping, so files from the image are owned by `nobody` (65534). Restart the workspace with `coder restart <workspace>` or the **Restart** button, which recreates the container. To do this automatically at boot, install the service from [Step 15 of the server setup](server-setup.md#step-15-restart-workspaces-after-a-host-reboot).

### Workspace stays in "Starting"

1. Read the startup log: `coder logs <workspace>`, or `/tmp/coder-startup-script.log` inside the workspace.
2. If the agent connected, check the Docker daemon: `coder ssh <workspace> -- tail -50 /tmp/dockerd.log`.
3. On the host, check that Sysbox is running (see above) and that the host has free memory and disk space:

    ```bash
    free -h
    df -h /data /coder-workspaces /var
    docker stats --no-stream
    ```

If the agent never connects, check `docker logs coder-<workspace-id>` on the host. The agent downloads its binary from the Coder server's access URL, so the container must be able to reach `CODER_ACCESS_URL`.

## Docker inside a workspace

### Docker daemon doesn't start

`docker ps` inside the workspace fails with "Cannot connect to the Docker daemon".

The workspace has no init system: the startup script starts `dockerd` in the background and writes its output to `/tmp/dockerd.log`. `systemctl` and `journalctl -u docker` don't work inside the workspace. The startup script also clears a stale `/var/run/docker.pid` left by an unclean stop and retries once, so restarting the workspace fixes most cases:

```bash
coder restart <workspace>
```

If that doesn't help, read `/tmp/dockerd.log` and check on the host that the container has what Docker-in-Docker needs:

```bash
CONTAINER=coder-<workspace-id>
docker inspect -f '{{.HostConfig.Runtime}}' $CONTAINER          # sysbox-runc
docker inspect -f '{{.HostConfig.SecurityOpt}}' $CONTAINER      # apparmor:unconfined seccomp:unconfined
docker inspect -f '{{range .Mounts}}{{.Destination}} {{end}}' $CONTAINER   # includes /var/lib/docker
docker volume ls | grep dind-cache
```

Each template sets these in its `docker_container` resource (`runtime = "sysbox-runc"`, `security_opts`, and the `coder-<owner>-<workspace>-dind-cache` volume at `/var/lib/docker`).

### Docker permission denied

`docker ps` fails with `permission denied while trying to connect to the Docker daemon socket`. The startup script makes `/var/run/docker.sock` accessible once `dockerd` is up, so this usually means the startup script didn't finish. Check the startup log and restart the workspace.

### Docker stops responding

Check memory and disk inside the workspace:

```bash
free -h
df -h /var/lib/docker /home/coder
tail -50 /tmp/dockerd.log
```

If the workspace runs out of memory, raise the template's memory limit (see [Workspace resources](#workspace-resources)). If `/var/lib/docker` is full, the user can remove unused images and containers with `docker system prune`; see [Disk space](../workspaces/lifecycle.md#disk-space).

To reset a workspace's Docker data entirely, stop `dockerd`, empty `/var/lib/docker`, and restart the workspace so the startup script starts `dockerd` again. This deletes every DDEV database, image and volume in the workspace, so export databases first (`ddev export-db` or `ddev snapshot`):

```bash
# Inside the workspace
sudo pkill -x dockerd
sudo rm -rf /var/lib/docker/*
exit
coder restart <workspace>
```

## Workspace resources

`cpu` and `memory` are template variables, not workspace parameters, so they apply to every workspace created from the template. `memory` is a hard limit in GB (default 8). `cpu` is a relative weight applied as Docker CPU shares (`cpu × 1024`), not a limit; a workspace can use idle cores beyond it.

To change them, push the template with new values, then update the workspaces so they move to the new template version:

```bash
coder templates push --directory freeform freeform --yes \
  --variable image_version=$(cat VERSION) \
  --variable workspace_image_registry=index.docker.io/ddev/coder-ddev \
  --variable memory=16
coder update <workspace>
```

The `make push-template-*` targets don't pass `cpu` or `memory`, so a later `make` push sets them back to their defaults. See [Template variables](overview.md#template-variables).

## Host disk and resources

Check where the space went:

```bash
df -h /data /coder-workspaces /var
docker system df
sudo du -sh /coder-workspaces/* | sort -h | tail -20
```

Stopped workspaces keep their home directory and Docker volumes until they are deleted. Delete unused workspaces, and remove what deleted workspaces left behind; see [Disk space](operations-guide.md#disk-space) in the operations guide. [Step 14 of the server setup](server-setup.md#step-14-set-up-workspace-lifecycle-cleanup) deletes idle workspaces automatically.

### `/var` fills up

containerd runs separately from Docker and keeps its own data in `/var/lib/containerd`. If the server was set up without moving containerd's data root to `/data`, image snapshots fill `/var`. Move it:

```bash
sudo systemctl stop docker containerd
sudo mv /var/lib/containerd /data/containerd
sudo sed -i 's|^root = .*|root = "/data/containerd"|' /etc/containerd/config.toml
sudo systemctl start containerd
sudo systemctl start docker
docker ps
```

[Step 2 of the server setup](server-setup.md#step-2-install-docker) sets this up on new servers.

## Recover a broken workspace

When a workspace can't be fixed, delete it and create it again. Deleting a workspace removes its home directory and its Docker volumes, including DDEV databases, so save what matters first.

From the workspace, export databases and copy projects out (this uses SSH after `coder config-ssh`):

```bash
# Inside the workspace, in each project
ddev export-db --file=/home/coder/myproject/db.sql.gz

# On your computer
ssh my-workspace.coder 'tar -czf - -C /home/coder myproject' > myproject.tar.gz
```

If the workspace doesn't start, an admin can copy the home directory on the host instead, from `/coder-workspaces/<owner>-<workspace>`.

Then delete and recreate the workspace, and restore:

```bash
coder delete my-workspace --yes
coder create --template freeform my-workspace --yes
ssh my-workspace.coder 'tar -xzf - -C /home/coder' < myproject.tar.gz
```

Inside the new workspace, start the project and import the database with `ddev import-db --file=db.sql.gz`.

## Common error messages

| Error | Meaning | What to do |
| --- | --- | --- |
| `runtime "sysbox-runc" not found` | Sysbox isn't installed on the host | Install Sysbox ([Step 4](server-setup.md#step-4-install-sysbox)) |
| `namespace {"time" ""} does not exist` | Docker 29 with Sysbox 0.6.x | Disable time namespaces in `/etc/docker/daemon.json` ([Step 2](server-setup.md#step-2-install-docker)) |
| `/usr/bin/sudo must be owned by uid 0` | The host rebooted and Docker restarted the container | `coder restart <workspace>` ([Step 15](server-setup.md#step-15-restart-workspaces-after-a-host-reboot)) |
| `Cannot connect to the Docker daemon` | `dockerd` isn't running in the workspace | Read `/tmp/dockerd.log`, restart the workspace |
| `no space left on device` | A disk is full | See [Host disk and resources](#host-disk-and-resources) |
| `OOMKilled` | The workspace hit its memory limit | Raise the `memory` template variable ([Workspace resources](#workspace-resources)) |
| `unable to pull image` | Wrong tag, registry or credentials | See [Image pull fails](#image-pull-fails) |
| `Signups are disabled` | GitHub sign-up isn't allowed | Set `CODER_OAUTH2_GITHUB_ALLOW_SIGNUPS=true` and restart Coder |

## Getting help

When you report a problem, include:

- `coder version`, and the `VERSION` file of the checkout you pushed from.
- The template name and the output of `coder show <workspace>`.
- The build and startup log: `coder logs <workspace> > workspace-logs.txt`.
- `/tmp/dockerd.log` from the workspace, if Docker is involved.
- The host's OS and kernel version, and `sysbox-runc --version`.
- The full error message.

More resources:

- [Operations guide](operations-guide.md)
- [User management](user-management.md)
- [Coder documentation](https://coder.com/docs)
- [Sysbox troubleshooting](https://github.com/nestybox/sysbox/blob/master/docs/user-guide/troubleshoot.md)
- [DDEV troubleshooting](https://docs.ddev.com/en/stable/users/usage/troubleshooting/)
- [coder-ddev issues on GitHub](https://github.com/ddev/coder-ddev/issues)
