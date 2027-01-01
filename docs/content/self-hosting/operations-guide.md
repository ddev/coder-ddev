# Operations Guide

This page covers the day-to-day work of running the templates: pushing them to Coder, choosing or building the workspace image, releasing new versions, backups and disk space. For installing the server itself, see [Server setup](server-setup.md).

## Before you start

You need:

- A Coder server, and Docker hosts with Sysbox that run its workspaces. See [Server setup](server-setup.md).
- The [Coder CLI](https://coder.com/docs/install/cli), logged in with `coder login <url>` as a user with the Owner or Template Admin role.
- A checkout of [ddev/coder-ddev](https://github.com/ddev/coder-ddev) and `make`.
- Terraform, only to run `make validate` and `make test-templates` before pushing.
- Docker on the machine you build on, only if you build your own image.

Run the commands on this page from the root of the checkout.

## Push the templates

```bash
make push-template-freeform
make push-template-drupal-core
make push-template-drupal-contrib
```

Each target:

1. Runs `make sync-shared`, which copies the shared modules and scripts from `modules/` and `shared/` into the template directory. `coder templates push` uploads only that one directory.
2. Runs `coder templates push` with `--variable image_version=<contents of VERSION>` and `--variable workspace_image_registry=index.docker.io/ddev/coder-ddev`. For `drupal-core` it also passes `cache_path`, which defaults to `$HOME/cache/drupal-core-seed`; override it with `make push-template-drupal-core DRUPAL_CACHE_PATH=/path/to/drupal-core-seed`.
3. Runs `coder templates edit` to set the display name and description. For `freeform` this also sets the default auto-stop to 24 hours.

`make push-all-templates` pushes all three and also `ci-lock`, a template that only the repository's CI uses on staging. On your own server, push the three templates individually instead.

`make help` lists every target and the variables you can override.

### Push without `make`

If you run `coder templates push` yourself, run `make sync-shared` first, and always pass `image_version`:

```bash
make sync-shared
coder templates push --directory freeform freeform --yes \
  --variable image_version="$(cat VERSION)"
```

Without `--variable image_version`, the template falls back to its default, `v0.1`, and new workspace builds use that old image.

### Auto-stop

Stopped workspaces use no CPU or memory. To set a default auto-stop for a template:

```bash
coder templates edit drupal-core --default-ttl 2h --yes
coder templates edit drupal-contrib --default-ttl 2h --yes
```

Users can change the schedule of their own workspaces. Every `make push-template-freeform` resets the `freeform` default to 24 hours (see `TEMPLATE_EDIT_freeform` in the `Makefile`), so change it there if you want a different value.

## The workspace image

All three templates use the same image, `ddev/coder-ddev:<version>`. It holds Ubuntu 24.04, the Docker daemon, DDEV, Node.js, Homebrew and the files copied into each workspace's home directory. See [`image/README.md`](https://github.com/ddev/coder-ddev/blob/main/image/README.md) for its contents.

### Use the published image

The root `VERSION` file names the tag that matches the templates in the same commit, and the DDEV project publishes that tag on Docker Hub. If you don't change `image/`, you don't need to build anything: push the templates and they pull `ddev/coder-ddev:<VERSION>`.

### Build your own image

```bash
make build                    # build ddev/coder-ddev:<VERSION> and :latest
make build-no-cache           # the same, without the build cache
make test                     # print the DDEV, Docker and Node.js versions in the image
make push                     # push both tags
make build-and-push           # build, then push
make info                     # show the version and image name
```

You can't push to `ddev/coder-ddev`. To use your own Docker Hub repository, override `IMAGE_NAME` both when you build and when you push the templates, so the templates point at it:

```bash
make build-and-push IMAGE_NAME=myorg/coder-ddev
make push-template-freeform IMAGE_NAME=myorg/coder-ddev
```

### Use a registry other than Docker Hub

The `make` targets always prefix `index.docker.io/`. For another registry, push the template yourself and pass the registry, and credentials if the registry is private:

```bash
make sync-shared
coder templates push --directory freeform freeform --yes \
  --variable image_version="$(cat VERSION)" \
  --variable workspace_image_registry=registry.example.com/team/coder-ddev \
  --variable registry_username=<user> \
  --variable registry_password=<token>
```

`registry_username` and `registry_password` are marked sensitive in the templates. Don't commit them to the template files.

### Build with GitHub Actions

For ddev/coder-ddev releases, the manually triggered [`push-image.yml`](https://github.com/ddev/coder-ddev/blob/main/.github/workflows/push-image.yml) workflow builds `linux/amd64` on GitHub's runners and pushes `ddev/coder-ddev:<VERSION>` and `ddev/coder-ddev:latest`. It needs:

- the repository secret `PUSH_SERVICE_ACCOUNT_TOKEN`, a 1Password service account token;
- the repository variable `DOCKERHUB_USERNAME`;
- a Docker Hub token in 1Password at `op://push-secrets/DOCKERHUB_TOKEN/credential`.

Run it from **Actions → Push Image → Run workflow**, or with `gh workflow run push-image.yml --ref <branch>`. A fork can use the same workflow after changing the image name and secrets.

## Release a new version

1. Change `image/` if needed, and set the new tag in `VERSION`:

    ```bash
    echo "v0.7" > VERSION
    ```

2. Build and push the image, with `make build-and-push` or the GitHub Actions workflow.
3. Push the templates. They pick up the new tag from `VERSION`; you never edit `image_version` in a `template.tf`.

`make deploy-all` does steps 2 and 3 in one go, but it pushes `ci-lock` too (see [Push the templates](#push-the-templates)).

### What existing workspaces get

Existing workspaces keep the template version they were built with until they are updated. The workspace page shows an **Update** button, or the owner runs:

```bash
coder update my-workspace
```

An update rebuilds the workspace with the active template version, including its `image_version`, so it also moves the workspace to the new image. `/home/coder`, the Docker volume with DDEV's images and databases, and the Homebrew volume are kept. Running DDEV projects need `ddev start` again afterwards.

## Test a template version before activating it

Push a version without making it active, try it in one workspace, then promote it:

```bash
# 1. Push without activating
make push-template-drupal-core ACTIVATE=false

# 2. Find the new version name (the newest row)
coder templates versions list drupal-core

# 3. Create a test workspace on that version
coder create --template drupal-core --template-version <version-name> test-workspace --yes

# 4. Check it; for drupal-core, the setup log
coder ssh test-workspace -- tail -40 /tmp/drupal-setup.log

# 5. Make it the active version
coder templates versions promote drupal-core <version-name>

# 6. Delete the test workspace
coder delete test-workspace --yes
```

Pushing again without `ACTIVATE=false` also activates the new version.

## Roll back

Promote the previous version:

```bash
coder templates versions list freeform
coder templates versions promote freeform <previous-version-name>
```

New workspaces and updates then use that version. Workspaces already updated to the bad version stay on it until their owners update again.

To roll back the code instead, check out the earlier commit and push with `make push-template-freeform`. Don't push an old `template.tf` with a bare `coder templates push`: without `--variable image_version`, it uses `v0.1`.

### Archive old versions

Each push adds a template version. `make archive-inactive-versions` archives every inactive version of the three templates, and skips versions that a workspace still uses.

## Manage other users' workspaces

Owners can act on any workspace with `<owner>/<workspace>`:

```bash
coder list -a                                   # every workspace
coder list -a --search "owner:alice"            # one user's workspaces
coder list -a --search "template:freeform"      # one template's workspaces
coder show alice/my-site
coder stop alice/my-site
coder delete alice/my-site --yes
```

`coder delete`, `coder stop` and `coder start` take one workspace each. Use a loop for several:

```bash
for ws in alice/site1 bob/site2; do coder delete "$ws" --yes; done
```

For everyday workspace commands, see [Workspace lifecycle](../workspaces/lifecycle.md) and [Using the Coder CLI](../workspaces/coder-cli.md).

### What deleting a workspace removes

- The workspace container.
- The Docker volumes `coder-<owner>-<workspace>-dind-cache` (`/var/lib/docker` inside the workspace) and `coder-<owner>-<workspace>-linuxbrew` (`/home/linuxbrew`).
- The home directory on the host, `/coder-workspaces/<owner>-<workspace>`. A destroy-time provisioner in the template removes it with `sudo /usr/local/bin/coder-delete-workspace-dir`, which you install during [server setup](server-setup.md#allow-coder-to-delete-workspace-directories).

If that provisioner fails, the directory stays behind; see [Orphaned workspace cleanup](#orphaned-workspace-cleanup).

## Backups

### Database and server configuration

Coder's PostgreSQL database holds every user, template and workspace record. If the system drive fails without a backup, all of those have to be recreated by hand. `scripts/coder-backup.sh` runs nightly as root. It dumps the database with `pg_dump -Fc`, then uses [duplicity](https://duplicity.us/) to upload the dump and the host configuration to S3, encrypted with a passphrase. The configuration includes `/etc/coder.d`, `/etc/letsencrypt`, the systemd units, sudoers drop-ins, Docker and registry config, the idle cleanup and Discord relay env files, and the Icinga certificates; paths that don't exist on your host are skipped. Workspace home directories in `/coder-workspaces` are not included.

Duplicity makes a full backup every 30 days and incremental backups in between, and removes backups older than 90 days. Set `FULL_EVERY` and `KEEP` in the env file to change that.

#### AWS setup

Create a private S3 bucket, and an IAM user whose only permissions are on that bucket:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {"Effect": "Allow", "Action": ["s3:ListBucket", "s3:GetBucketLocation"], "Resource": "arn:aws:s3:::YOUR_BUCKET"},
    {"Effect": "Allow", "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"], "Resource": "arn:aws:s3:::YOUR_BUCKET/*"}
  ]
}
```

Store the IAM user's access key and a long random passphrase in a password manager. A restore needs both, so keep them somewhere other than the server.

#### Install

```bash
REPO=~/workspace/coder-ddev   # adjust if your repo is elsewhere

sudo apt-get install -y duplicity python3-boto3

sudo install -m 755 $REPO/scripts/coder-backup.sh /usr/local/bin/coder-backup
sudo install -m 755 $REPO/scripts/coder-restore-test.sh /usr/local/bin/coder-restore-test
sudo install -m 644 $REPO/scripts/coder-backup.service $REPO/scripts/coder-backup.timer \
  $REPO/scripts/coder-backup-failed.service /etc/systemd/system/

sudo tee /etc/coder-backup.env > /dev/null <<'EOF'
BACKUP_TARGET=s3://YOUR_BUCKET/coder.example.com
PASSPHRASE=REPLACE_WITH_PASSPHRASE
AWS_ACCESS_KEY_ID=REPLACE_WITH_KEY_ID
AWS_SECRET_ACCESS_KEY=REPLACE_WITH_SECRET
AWS_DEFAULT_REGION=us-east-1
EOF
sudo chmod 600 /etc/coder-backup.env

sudo systemctl daemon-reload
sudo systemctl enable --now coder-backup.timer
```

Run the first backup and the restore test by hand:

```bash
sudo systemctl start coder-backup.service
sudo journalctl -u coder-backup -q -n 20
sudo bash -c 'set -a; source /etc/coder-backup.env; set +a; coder-restore-test'
```

The restore test restores the latest dump into a scratch database, prints its user and template counts, and drops the scratch database. Run it again after any change to the backup setup.

#### Alerts

When `coder-backup.service` fails, `coder-backup-failed.service` posts to Discord through the relay from [Step 11 of the server setup](server-setup.md#step-11-set-up-discord-notifications). Without the relay, replace its `ExecStart` with your own alert.

A backup that stops running entirely does not fail, so also monitor the age of `/var/lib/coder-backup/last-success`, which holds the time of the last successful backup. coder.ddev.com does this in Icinga Director with a service that runs `check_file_age -f /var/lib/coder-backup/last-success -w 93600 -c 180000`, which warns after 26 hours and goes critical after 50.

#### Practice a recovery

A backup that has never been recovered isn't known to work. Once a quarter, and after any change to the backup setup, recover it on a machine other than the server, with only the secrets from your password manager. This is the situation after a server is lost.

`scripts/coder-backup-verify.sh` needs only Docker. It downloads the latest backup with duplicity in an Ubuntu container, and loads the database dump into a scratch PostgreSQL 16 container. Then it lists the users, templates and workspaces in the dump, and the time of its newest audit log entry.

1. Write the backup secrets to a private env file. This example reads them with the 1Password CLI:

    ```bash
    ITEM="op://YOUR_VAULT/YOUR_BACKUP_ITEM"
    umask 077
    cat > ~/tmp/coder-backup.env <<EOF
    BACKUP_TARGET=s3://$(op read "$ITEM/bucket")/coder.example.com
    PASSPHRASE=$(op read "$ITEM/duplicity passphrase")
    AWS_ACCESS_KEY_ID=$(op read "$ITEM/AWS_ACCESS_KEY_ID")
    AWS_SECRET_ACCESS_KEY=$(op read "$ITEM/AWS_SECRET_ACCESS_KEY")
    AWS_DEFAULT_REGION=$(op read "$ITEM/region")
    EOF
    ```

2. Run the script from a checkout of this repository:

    ```bash
    scripts/coder-backup-verify.sh ~/tmp/coder-backup.env
    ```

3. Check the output:
    - "Chain end time" is from the last nightly backup.
    - `/var/backups/coder/coder.dump`, `/root/coder-pg-password` and `/etc/coder.d/coder.env` are present.
    - The users, templates and workspaces match `coder users list` and `coder list -a` on the live server, apart from changes made since the backup.

4. Delete the env file, because it contains the secrets. The script has already deleted the restored files:

    ```bash
    rm ~/tmp/coder-backup.env
    ```

`/etc/coder-backup.env` itself is not in the backup, because its secrets live in your password manager.

#### Restore after losing the server

1. Rebuild the host by following the [server setup](server-setup.md) through Step 5, but skip "Create the Coder database and user". Install `duplicity` and `python3-boto3`, and write `/etc/coder-backup.env` as shown in [Install](#install).
2. Restore the backup to a staging directory:

    ```bash
    sudo bash -c 'set -a; source /etc/coder-backup.env; set +a; duplicity restore "$BACKUP_TARGET" /root/restore'
    ```

3. Restore the database before starting Coder. The dump assigns its objects to the `coder` user, so create that user first with the old password:

    ```bash
    sudo -u postgres psql -v pw="$(sudo cat /root/restore/root/coder-pg-password)" <<'EOF'
    CREATE USER coder WITH PASSWORD :'pw';
    CREATE DATABASE coder OWNER coder;
    EOF
    sudo cat /root/restore/var/backups/coder/coder.dump | sudo -u postgres pg_restore --dbname coder
    sudo install -m 600 /root/restore/root/coder-pg-password /root/coder-pg-password
    ```

    The `postgres` user can't read `/root`, so `pg_restore` reads the dump from standard input.

4. Copy `/etc/coder.d`, `/etc/letsencrypt` and the other files you need from `/root/restore` into place with `sudo cp -a`.
5. Continue the server setup from Step 6. Where a step creates a file that the backup holds, use the restored file instead. The database already holds the users, templates and API tokens, so skip the steps that create them.

### Workspace data

The nightly backup doesn't include workspaces. Each workspace keeps its data in:

- its home directory, `/coder-workspaces/<owner>-<workspace>` on the host;
- the Docker volume `coder-<owner>-<workspace>-dind-cache`, which holds DDEV's images, containers and database volumes.

To copy one workspace's data by hand, stop the workspace first, then:

```bash
# Home directory
sudo tar -czf workspace-home.tar.gz -C /coder-workspaces <owner>-<workspace>

# Docker volume
docker run --rm \
  -v coder-<owner>-<workspace>-dind-cache:/source:ro \
  -v "$PWD":/backup \
  ubuntu:24.04 \
  tar -czf /backup/docker-volume.tar.gz -C /source .

# Restore the Docker volume
docker volume create coder-<owner>-<workspace>-dind-cache
docker run --rm \
  -v coder-<owner>-<workspace>-dind-cache:/target \
  -v "$PWD":/backup \
  ubuntu:24.04 \
  tar -xzf /backup/docker-volume.tar.gz -C /target
```

For a single project, `ddev export-db` or `ddev snapshot` inside the workspace is usually simpler.

## Disk space

Stopping a workspace frees its CPU and memory, but not its disk: the home directory and the `dind-cache` volume, often several GB, stay until the workspace is deleted. Without a policy, stopped workspaces accumulate and fill the Docker data disk.

When disk space runs low:

1. Check usage. On coder.ddev.com, Docker's data root is `/data`; on a default install it is `/var/lib/docker`.

    ```bash
    df -h /var/lib/docker /coder-workspaces
    docker system df
    sudo du -sh /coder-workspaces/* | sort -h | tail
    ```

2. Find workspaces that haven't been used for a while. The **Last used** column on the dashboard's **Workspaces** page shows it, or:

    ```bash
    coder list -a -o json | jq -r '.[] | "\(.last_used_at)\t\(.owner_name)/\(.name)"' | sort
    ```

3. Delete the ones that aren't needed, one `coder delete <owner>/<workspace> --yes` per workspace (see [Manage other users' workspaces](#manage-other-users-workspaces)).
4. Remove orphaned directories and volumes (see [Orphaned workspace cleanup](#orphaned-workspace-cleanup)).
5. If you build images on the host, clear the build cache with `docker buildx prune -f`.

### Automated idle workspace cleanup

`scripts/workspace-lifecycle-cleanup.sh` deletes idle workspaces after warning their owners by email. coder.ddev.com runs it daily from a systemd timer; [Step 14 of the server setup](server-setup.md#step-14-set-up-workspace-lifecycle-cleanup) installs it, together with the `workspace-janitor` account and token it uses.

A workspace's last use is the later of:

- Coder's `last_used_at`, which covers connections made through Coder: SSH, VS Code, terminals and apps. Restarting a workspace from the command line doesn't update it.
- The start of the last Claude Code self-hosted runner session. Coder doesn't see these sessions, because the runner connects out to Anthropic. The script reads the modification time of `workspace/runner-*/_sessions` in each workspace's home under `WORKSPACE_HOMES_DIR` (default `/coder-workspaces`). A runner that only waits for sessions doesn't count as use.

Codex remote control isn't detected. List workspaces used only that way in `EXCLUDE_WORKSPACES`.

The policy:

- After **7 days** idle (`NOTIFY_DAYS`), the owner gets an email, sent through Mailgun, saying the workspace will be deleted.
- If the workspace is still unused **7 days** after the notice (`DELETE_AFTER_DAYS`), it is deleted with `coder delete`.
- If the owner uses the workspace before then, the pending notice is cleared.
- Owners listed in `EXCLUDE_OWNERS` (default `ci-bot`) and workspaces listed in `EXCLUDE_WORKSPACES` are skipped, and any pending notice is cleared. Both are separated by spaces, such as `EXCLUDE_WORKSPACES="alice/codex bob/demo"`. Set them in `/etc/workspace-lifecycle-cleanup.env`.

The first run on an existing server only sends notices, so nothing is deleted until a full grace period has passed.

The script records which workspaces have been notified, and when, in a JSON file set by `STATE_FILE`. The server setup sets it to `/var/lib/workspace-lifecycle-cleanup/state.json`; the script's own default, `scripts/state/workspace-lifecycle-state.json`, is relative to the directory it runs in.

Without `--force`, the script only prints what it would do:

```bash
./scripts/workspace-lifecycle-cleanup.sh            # dry run: no email, no deletion, no state written
./scripts/workspace-lifecycle-cleanup.sh --force    # send notices, delete, save state
```

It needs:

- the `coder` CLI, authenticated with `coder login` or `CODER_URL` and `CODER_SESSION_TOKEN`, as a user with the Owner role. Owner is the only built-in role that can list and delete every user's workspaces;
- `jq` and `curl`;
- `MAILGUN_API_KEY` and `MAILGUN_DOMAIN` for `--force` runs (`MAILGUN_BASE_URL` for an EU-region domain).

The notice email is written for coder.ddev.com. On your own server, also set `MAILGUN_FROM` (default `DDEV Coder <support@ddev.com>`) and `ANNOUNCE_URL` (default a ddev.com blog post that the email links to). The script header lists every setting.

If the [Discord relay](server-setup.md#step-11-set-up-discord-notifications) runs at `DISCORD_RELAY_URL` (default `http://localhost:9876/`), each notice also posts **Workspace Deletion Threatened** to Discord. A missing relay never blocks the email. The deletion itself shows up as Coder's own **Workspace Deleted** event.

On the server, check runs with:

```bash
systemctl list-timers workspace-lifecycle-cleanup.timer
sudo journalctl -u workspace-lifecycle-cleanup -q -n 50
```

!!! warning "Token expiry"
    Coder caps the lifetime of tokens for Owner accounts at `CODER_MAX_ADMIN_TOKEN_LIFETIME`, one week by default, not at `CODER_MAX_TOKEN_LIFETIME`. Raise it before you create the janitor's token, as Step 14 describes. If you can't, set a reminder to replace the token before it expires: an expired token makes every run fail, and only the journal shows the authentication error.

#### Purge idle workspaces at once

`--purge-idle-days=N` skips the notices and the grace period, and deletes every workspace idle at least `N` days. `EXCLUDE_OWNERS` and `EXCLUDE_WORKSPACES` still apply. It sends no email, needs no Mailgun credentials, and doesn't read or write the state file; the next normal run drops state entries for the purged workspaces. Use it when owners have already been warned some other way and you need the disk space now:

```bash
./scripts/workspace-lifecycle-cleanup.sh --purge-idle-days=14           # preview
./scripts/workspace-lifecycle-cleanup.sh --purge-idle-days=14 --force   # delete
```

!!! warning
    A purge has no grace period. Read the preview list before you add `--force`.

### Orphaned workspace cleanup

A workspace's host directory or volumes can be left behind when the destroy provisioner fails, for example because the `coder-delete-workspace-dir` sudo rule is missing. `scripts/cleanup-deleted-workspaces.sh` finds them:

```bash
./scripts/cleanup-deleted-workspaces.sh            # dry run: list what would be deleted, with sizes
./scripts/cleanup-deleted-workspaces.sh --force    # delete
```

It compares `coder list --all` with the directories in `/coder-workspaces` and the Docker volumes named `coder-*-dind-cache` and `coder-*-linuxbrew`, and lists anything that belongs to no existing workspace. If `coder list` returns no workspaces at all, it refuses to delete anything, in case the CLI is logged in to the wrong server or not at all. Set `WORKSPACES_DIR` if your workspace directories live somewhere else.

Run it as a normal user, not root, on the Docker host. It needs the `coder` CLI logged in as an Owner, membership of the `docker` group for `docker volume rm`, and `sudo` to run `/usr/local/bin/coder-delete-workspace-dir`.

## Quick checks

```bash
coder templates list                         # are the templates there, and which version is active?
coder list -a                                # workspace status, including failed builds
coder logs <owner>/<workspace>               # build logs of a workspace
coder ssh <owner>/<workspace> -- docker info                 # is the workspace's Docker daemon up?
coder ssh <owner>/<workspace> -- tail -40 /tmp/dockerd.log   # why the Docker daemon didn't start
docker stats --no-stream $(docker ps -q --filter name=coder-)  # resource use per workspace container, on the host
```

Workspace containers are named `coder-<workspace-id>`. See [Troubleshooting](troubleshooting.md) for more.

## Security notes

- Workspaces run with the `sysbox-runc` runtime and `privileged = false`. Sysbox gives each workspace its own Docker daemon inside a user namespace, so no workspace sees the host's Docker socket or another workspace's containers.
- The templates set `apparmor:unconfined` and `seccomp:unconfined` on the workspace container, which the Docker daemon inside it needs. Sysbox's user namespace isolation is what separates the workspace from the host.
- The `coder` user has passwordless `sudo` inside its workspace. Treat anything installed in a workspace as under the user's control.
- Workspace apps and sites are reached through the Coder server's proxy, not through ports published on the host. They are private to the owner unless the owner turns on public sharing (see [Sharing your site](../freeform/sharing.md)).

## More information

- [Coder documentation](https://coder.com/docs)
- [Sysbox documentation](https://github.com/nestybox/sysbox/tree/master/docs)
- [DDEV documentation](https://docs.ddev.com/)
