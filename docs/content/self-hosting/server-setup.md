# Server Setup

This guide sets up a Coder server for the coder-ddev templates on a fresh Ubuntu 24.04 LTS (or later LTS) host. It follows the setup of coder.ddev.com and staging-coder.ddev.com, so the hosting provider, DNS provider, monitoring and access policy are examples. Replace `coder.example.com` with your own hostname throughout.

## Overview

| Step | What | Needed? |
| --- | --- | --- |
| [1](#step-1-provision-the-server-hetzner) | Provision a Hetzner dedicated server | Only on bare metal at Hetzner |
| [2](#step-2-install-docker) | Docker from Docker's apt repository, firewall | Yes |
| [3](#step-3-set-up-the-registry-mirror) | Pull-through registry mirror | Recommended |
| [4](#step-4-install-sysbox) | Sysbox, for Docker inside workspaces | Yes |
| [5](#step-5-install-postgresql) | PostgreSQL for Coder's database | Recommended |
| [6](#step-6-get-a-tls-certificate) | Wildcard TLS certificate | Yes, unless a reverse proxy terminates TLS |
| [7](#step-7-install-terraform) | Terraform | Yes |
| [8](#step-8-install-coder) | Coder server, workspace directory cleanup, GitHub OAuth | Yes |
| [9](#step-9-push-the-templates) | Push the templates | Yes |
| [10](#step-10-set-up-the-drupal-core-seed-cache-optional) | Drupal core seed cache | Recommended for `drupal-core` |
| [11](#step-11-set-up-discord-notifications) | Discord notifications | Optional |
| [12](#step-12-set-up-icinga2-monitoring) | Icinga2 monitoring | DDEV infrastructure only |
| [13](#step-13-configure-github-actions-ci) | CI against a staging server | Only for the coder-ddev repository or a fork |
| [14](#step-14-set-up-workspace-lifecycle-cleanup) | Idle workspace cleanup | Optional |
| [15](#step-15-restart-workspaces-after-a-host-reboot) | Restart workspaces after a reboot | Recommended |

If you already run Coder, you need Steps 2, 4 and 9 and the [workspace directory cleanup](#allow-coder-to-delete-workspace-directories) from Step 8.

## Step 1: Provision the server (Hetzner)

Skip this step if you already have a clean Ubuntu 24.04 LTS install. The example matches `staging-coder.ddev.com` (Intel i7-6700, 64 GB RAM, 2 × 512 GB NVMe) and works unchanged on larger hardware.

The layout uses LVM on the system disk and a plain ext4 partition on the second disk:

| Mount | Source | Size (476 GiB disks) | Purpose |
| --- | --- | --- | --- |
| `/boot` | `/dev/nvme0n1p1` | 1 G | kernel and bootloader |
| `/` | `vg0/root` | 40 G | root filesystem |
| `/var` | `vg0/var` | 30 G | logs and packages |
| `/data` | `vg0/data` | rest of disk 1 (~400 G) | Docker and containerd data (Step 2) |
| `/coder-workspaces` | `/dev/nvme1n1p1` | all of disk 2 (~470 G) | workspace home directories |

With LVM you can grow `root`, `var` or `data` later with `lvextend -r`. Because `data` takes the rest of the volume group, it grows with the disk.

!!! note "Software RAID"
    This guide uses `SWRAID 0` (no RAID) because the two disks have different jobs. With two matched disks in production, use `SWRAID 1` with `SWRAIDLEVEL 1` and adjust the `PART` lines as described in Hetzner's installimage documentation. RAID 1 on the system disk is a good idea; you can leave the workspace disk out of the array if you want to grow it separately.

!!! note "Boot mode"
    Hetzner servers boot in Legacy/BIOS mode, and Hetzner Robot has no UEFI switch when you activate the rescue system. Switching to UEFI needs vKVM access or a support ticket. This guide assumes Legacy/BIOS. If you switch to UEFI, add `PART /boot/efi esp 256M` as the first partition.

### Activate the rescue system

In [Hetzner Robot](https://robot.hetzner.com), open your server's **Rescue** tab. Select **Linux**, leave the public key empty (you log in with the password Robot emails you), keyboard `us`, and click **Activate rescue system**. Then trigger a hardware reset from the **Reset** tab. After about a minute, SSH in:

```bash
ssh root@YOUR_SERVER_IP
```

The login banner shows your hardware and "Rescue System (via Legacy/CSM) up since…".

### Write the installimage config file

`installimage` has an interactive `mcedit` editor, but pasting into it over SSH mangles whitespace and breaks the config without telling you. Write the config to a file instead and pass it with `-a -c`:

```bash
cat > /tmp/install.conf <<'EOF'
DRIVE1 /dev/nvme0n1
DRIVE2 /dev/nvme1n1
SWRAID 0
BOOTLOADER grub
HOSTNAME staging-coder.ddev.com

IMAGE /root/.oldroot/nfs/install/../images/Ubuntu-2404-noble-amd64-base.tar.zst

PART /boot  ext4  1G
PART lvm    vg0   all

LV vg0 root  /      ext4   40G
LV vg0 var   /var   ext4   30G
LV vg0 data  /data  ext4   all

SSHKEYS_URL https://github.com/YOUR_GITHUB_USERNAME.keys
EOF
```

Replace `staging-coder.ddev.com` with your hostname and `YOUR_GITHUB_USERNAME` with the GitHub account whose public keys should be installed.

!!! note "Choosing the hostname"
    The Coder server's hostname must not fall under the wildcard used for workspace app URLs. coder.ddev.com serves workspace apps on `*.coder.ddev.com`, so the server is `coder.ddev.com`, and the staging server is `staging-coder.ddev.com` with `*.staging-coder.ddev.com` for its workspaces.

!!! warning "Check which drive is which before you set `DRIVE1` and `DRIVE2`"
    installimage wipes every drive listed in a `DRIVE` line. NVMe device names follow the order in which the kernel finds the drives, so they can change between boots and after Hetzner replaces a drive. Identify each drive by model, size, serial and existing filesystem:

    ```bash
    lsblk -o NAME,SIZE,FSTYPE,MODEL,SERIAL
    blkid /dev/nvme*n1
    ```

    When you reinstall a server whose workspace drive must survive, such as after a failed system drive, list only the system drive as `DRIVE1`. Remove the `DRIVE2` line, skip the second-disk setup below, and mount the existing drive by UUID instead.

The image filename changes from time to time. Check that it exists in the rescue system, and fix `/tmp/install.conf` if it doesn't match:

```bash
ls /root/.oldroot/nfs/install/../images/ | grep -i ubuntu-2404
```

### Run installimage

```bash
installimage -a -c /tmp/install.conf
```

`-a` skips the editor and `-c` reads the config file. installimage checks the syntax and doesn't ask for confirmation: it waits 20 seconds, during which Ctrl-C aborts, then wipes the listed drives, partitions them, installs Ubuntu, configures grub and installs the keys from `SSHKEYS_URL`. This takes 3–6 minutes. Then reboot:

```bash
reboot
```

### First login and second-disk setup

Wait about a minute for the new system to boot. Its SSH host key differs from the rescue system's, so remove the old entry and log in with your GitHub key:

```bash
ssh-keygen -R YOUR_SERVER_IP
ssh root@YOUR_SERVER_IP
```

installimage only partitions the first drive when `SWRAID 0` is set, so the second disk is still blank. Some installimage versions offer a `POST_INSTALL` hook for this, but it fails silently; set up the disk by hand:

```bash
sudo parted -s /dev/nvme1n1 mklabel gpt mkpart primary ext4 1MiB 100%
sudo udevadm settle
sudo mkfs.ext4 -L coder-workspaces /dev/nvme1n1p1
sudo mkdir -p /coder-workspaces
UUID=$(sudo blkid -s UUID -o value /dev/nvme1n1p1)
echo "UUID=$UUID  /coder-workspaces  ext4  defaults,nofail  0 2" | sudo tee -a /etc/fstab
sudo mount -a
```

`nofail` keeps a failing disk from dropping the server into emergency mode at boot.

### Verify

```bash
hostnamectl
df -h
lsblk
```

`df -h` shows the five mounts (`/boot`, `/`, `/var`, `/data`, `/coder-workspaces`) at the sizes above, and `lsblk` shows LVM logical volumes on `nvme0n1` and one ext4 partition on `nvme1n1`.

## Step 2: Install Docker

Install Docker from Docker's apt repository. Sysbox doesn't work with the snap package.

```bash
# Prerequisites
sudo apt-get update
sudo apt-get install -y ca-certificates curl

# Docker's GPG key and apt repository (DEB822 format)
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | \
  sudo tee /etc/apt/keyrings/docker.asc > /dev/null
sudo chmod a+r /etc/apt/keyrings/docker.asc
printf "Types: deb\nURIs: https://download.docker.com/linux/ubuntu\nSuites: %s\nComponents: stable\nArch: %s\nSigned-By: /etc/apt/keyrings/docker.asc\n" \
  "$(. /etc/os-release && echo "$VERSION_CODENAME")" \
  "$(dpkg --print-architecture)" | \
  sudo tee /etc/apt/sources.list.d/docker.sources > /dev/null

# Install Docker
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io

# Keep Docker's data under /data.
# Docker 29 gives containers a time namespace by default, which Sysbox 0.6.x
# can't run: workspaces fail with
# 'OCI runtime create failed: namespace {"time" ""} does not exist'.
# coder.ddev.com keeps "time-namespaces": false with Sysbox 0.7.1 as well.
sudo tee /etc/docker/daemon.json > /dev/null <<'EOF'
{
  "data-root": "/data/docker",
  "features": {
    "time-namespaces": false
  }
}
EOF

# containerd is a separate daemon with its own data root (/var/lib/containerd).
# Move it to /data too, or image snapshots fill /var.
sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml > /dev/null
sudo sed -i 's|^root = .*|root = "/data/containerd"|' /etc/containerd/config.toml

# The package already started both daemons; restart them to apply the config
sudo systemctl enable containerd docker
sudo systemctl restart containerd docker

# Verify
docker --version
docker info --format '{{.DockerRootDir}}'   # /data/docker
```

If you don't use a separate `/data` volume, drop the `data-root` line and the containerd `sed`, but keep the `time-namespaces` setting.

coder.ddev.com's `daemon.json` also sets `"bip": "172.20.0.1/16"` and `"default-address-pools": [{"base": "172.25.0.0/16", "size": 24}]`. Add settings like these if Docker's default address ranges overlap networks your server needs to reach.

### Configure the firewall

Enable UFW and open the ports for SSH, Coder and the registry mirror. Port 5000 is the registry mirror (Step 3); only this host's workspaces need it, so the rule allows only Docker's address range. coder.ddev.com also opens port 5665 to its Icinga2 monitoring server (Step 12); leave that rule out if you don't use Icinga2.

```bash
sudo ufw allow 22
sudo ufw allow 80
sudo ufw allow 443
sudo ufw allow from 172.16.0.0/12 to any port 5000 proto tcp comment 'registry mirror: workspaces only'
sudo ufw allow from 45.79.99.253 to any port 5665/tcp   # monitor.ddev.com
sudo ufw enable
sudo ufw status
```

Expected output:

```text
Status: active

To                         Action      From
--                         ------      ----
443                        ALLOW       Anywhere
80                         ALLOW       Anywhere
22                         ALLOW       Anywhere
5000/tcp                   ALLOW       172.16.0.0/12              # registry mirror: workspaces only
5665/tcp                   ALLOW       45.79.99.253
443 (v6)                   ALLOW       Anywhere (v6)
80 (v6)                    ALLOW       Anywhere (v6)
22 (v6)                    ALLOW       Anywhere (v6)
```

## Step 3: Set up the registry mirror

A pull-through registry mirror caches Docker Hub images on the host. Workspaces pull DDEV's images from it instead of Docker Hub, which makes first starts faster and avoids Docker Hub rate limits.

The templates find the mirror themselves. When each workspace starts, its startup script:

1. Uses the `docker_registry_mirror` template variable, if set.
2. Otherwise tries `http://<coder-host>:5000`, where `<coder-host>` comes from the agent's URL (`CODER_AGENT_URL`), and uses it if `GET /v2/` answers.
3. Otherwise runs without a mirror.

So a mirror on port 5000 of the Coder host needs no template configuration. To use a mirror elsewhere, push the templates with `--variable docker_registry_mirror=http://mirror.example.com:5000`; see [Template variables](overview.md#template-variables).

### Create directories and config

```bash
sudo mkdir -p /opt/registry/data

sudo tee /opt/registry/config.yml > /dev/null <<'EOF'
version: 0.1
log:
  level: info
storage:
  filesystem:
    rootdirectory: /var/lib/registry
http:
  addr: :5000
proxy:
  remoteurl: https://registry-1.docker.io
EOF
```

### Firewall

The UFW rule from Step 2 allows port 5000 only from `172.16.0.0/12`, Docker's default address range. Workspaces reach the mirror at the host's public name, and the host sees those connections coming from their Docker addresses. Check that every Docker network on the host is inside that range:

```bash
docker network inspect $(docker network ls -q) --format '{{.Name}} {{range .IPAM.Config}}{{.Subnet}} {{end}}'
grep -A5 default-address-pools /etc/docker/daemon.json
```

Add a matching `ufw allow from <subnet> to any port 5000 proto tcp` rule for any subnet outside it.

Keep the mirror off the public internet. Otherwise anyone can pull images through it, which uses the host's bandwidth and fills the disk it shares with Coder and the workspaces.

The systemd unit below runs the mirror with `--network host`, so UFW controls port 5000. A unit that publishes the port with `-p 0.0.0.0:5000:5000` bypasses UFW, because Docker's rules for a published port take effect first. To fix such a unit, replace that line with `--network host`, then run `sudo systemctl daemon-reload` and `sudo systemctl restart registry-mirror`.

### Create a systemd unit

```bash
sudo tee /etc/systemd/system/registry-mirror.service > /dev/null <<'EOF'
[Unit]
Description=Docker Registry Pull-Through Cache (registry:3)
After=network-online.target docker.service
Wants=network-online.target docker.service

[Service]
Type=simple
Restart=always
RestartSec=5

# Clean up any previous instance
ExecStartPre=-/usr/bin/docker rm -f registry-mirror

# --network host, not -p: Docker's rules for a published port take effect
# before UFW's, so a published port 5000 would be open to everyone whatever
# UFW says.
ExecStart=/usr/bin/docker run --rm \
  --name registry-mirror \
  --network host \
  -v /opt/registry/config.yml:/etc/distribution/config.yml:ro \
  -v /opt/registry/data:/var/lib/registry \
  registry:3

ExecStop=/usr/bin/docker stop registry-mirror

[Install]
WantedBy=multi-user.target
EOF
```

### Enable and start

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now registry-mirror
sudo systemctl status registry-mirror
```

### Verify

```bash
# Returns a repository list (empty at first), not a connection error
curl http://localhost:5000/v2/_catalog
```

### Prune the cache weekly

The mirror never shrinks on its own. Its expiry leaves the cached layers on disk, and every tag ever pulled stays, so the cache grows by each DDEV release and each test image. `/opt/registry/data` is on the root filesystem, so it can fill the disk.

`prune-registry-mirror` stops the mirror, empties its data directory and starts it again. While the mirror is stopped, workspaces pull from Docker Hub directly. Install it with a weekly timer:

```bash
REPO=~/workspace/coder-ddev

sudo install -m 755 $REPO/scripts/prune-registry-mirror /usr/local/bin/
sudo install -m 644 $REPO/scripts/prune-registry-mirror.service /etc/systemd/system/
sudo install -m 644 $REPO/scripts/prune-registry-mirror.timer /etc/systemd/system/

sudo systemctl daemon-reload
sudo systemctl enable --now prune-registry-mirror.timer
systemctl list-timers prune-registry-mirror.timer
```

To prune only when the cache is large, edit `/etc/systemd/system/prune-registry-mirror.service` and add `--min-size-gb 10` to `ExecStart`. To prune now, run `sudo systemctl start prune-registry-mirror.service`; `journalctl -u prune-registry-mirror.service` shows how much it freed.

## Step 4: Install Sysbox

Sysbox lets each workspace run its own Docker daemon without `--privileged`. It has no apt repository; install the `.deb` package.

```bash
# Prerequisite
sudo apt-get install -y jq

# Download the package (check https://github.com/nestybox/sysbox/releases for the latest version)
SYSBOX_VERSION=0.7.1
wget https://github.com/nestybox/sysbox/releases/download/v${SYSBOX_VERSION}/sysbox-ce_${SYSBOX_VERSION}.linux_amd64.deb

# The installer restarts Docker; stop running containers first
sudo systemctl stop registry-mirror

# Install
sudo apt-get install -y ./sysbox-ce_${SYSBOX_VERSION}.linux_amd64.deb

# Start the registry mirror again
sudo systemctl start registry-mirror

# Verify
sysbox-runc --version
sudo systemctl status sysbox -n20
docker info | grep -i runtimes   # lists sysbox-runc
```

See the [Sysbox installation guide](https://github.com/nestybox/sysbox/blob/master/docs/user-guide/install-package.md) for details.

## Step 5: Install PostgreSQL

Without `CODER_PG_CONNECTION_URL`, Coder runs a built-in PostgreSQL, which is fine for a single server. An external PostgreSQL is needed to run more than one Coder server replica, and moving to one later is work, so set it up now.

```bash
# Ubuntu's default repositories have a current version
sudo apt-get install -y postgresql

sudo systemctl enable --now postgresql
sudo systemctl status postgresql
```

### Create the Coder database and user

```bash
sudo -u postgres psql <<'EOF'
CREATE USER coder WITH PASSWORD 'strongpasswordhere';
CREATE DATABASE coder OWNER coder;
EOF
```

Replace `strongpasswordhere` with a strong password and keep it; Coder's configuration needs it in Step 8.

### Verify the connection

```bash
psql -U coder -h localhost -d coder -c '\conninfo'
# Enter the password when prompted
```

If this fails with a peer authentication error, check that `/etc/postgresql/*/main/pg_hba.conf` has an `md5` or `scram-sha-256` entry for TCP connections from `localhost`. Ubuntu's default configuration has one.

## Step 6: Get a TLS certificate

Coder has no built-in Let's Encrypt support; it reads certificate files. Get the certificate before you configure Coder. Use the DNS-01 challenge: it's the only challenge that issues wildcard certificates, it doesn't need port 80, and it works before DNS points at the new server.

### Install certbot and a DNS provider plugin

```bash
sudo apt-get install -y certbot
```

Then install the plugin for your DNS provider. Common providers:

| Provider | Package |
| --- | --- |
| Cloudflare | `python3-certbot-dns-cloudflare` |
| AWS Route 53 | `python3-certbot-dns-route53` |
| DigitalOcean | `python3-certbot-dns-digitalocean` |
| Google Cloud DNS | `python3-certbot-dns-google` |

```bash
# Example for Cloudflare:
sudo apt-get install -y python3-certbot-dns-cloudflare
```

See [certbot's DNS plugin list](https://eff-certbot.readthedocs.io/en/stable/using.html#dns-plugins) for the others.

### Create the provider credentials file

Each plugin needs API credentials. For Cloudflare, create an API token with **Zone / DNS / Edit** permission for the one zone (not a Global API Key), then:

```bash
sudo mkdir -p /etc/letsencrypt/secrets
sudo chmod 700 /etc/letsencrypt/secrets
sudo tee /etc/letsencrypt/secrets/cloudflare.ini > /dev/null <<'EOF'
dns_cloudflare_api_token = YOUR_CLOUDFLARE_API_TOKEN
EOF
sudo chmod 600 /etc/letsencrypt/secrets/cloudflare.ini
```

### Request the certificate

The certificate must cover the base domain and the wildcard. The wildcard is for workspace app URLs such as `ddev-web--myworkspace--rfay.coder.example.com`.

```bash
sudo certbot certonly \
  --dns-cloudflare \
  --dns-cloudflare-credentials /etc/letsencrypt/secrets/cloudflare.ini \
  -d coder.example.com \
  -d '*.coder.example.com' \
  --email you@example.com \
  --agree-tos \
  --non-interactive
```

For another DNS provider, replace `--dns-cloudflare` and `--dns-cloudflare-credentials` with that plugin's options. Certbot stores the certificate in `/etc/letsencrypt/live/coder.example.com/`.

If you already have a certificate for only `coder.example.com`, run the same command with `--expand` added. The paths stay the same, so Coder's configuration doesn't change.

### Set up renewal with a Coder restart

Certbot installs a systemd timer that renews the certificate. Add a deploy hook that fixes the certificate permissions and restarts Coder after each renewal. Replace `coder.example.com` in the paths:

```bash
sudo tee /etc/letsencrypt/renewal-hooks/deploy/restart-coder.sh > /dev/null <<'EOF'
#!/bin/bash
# live/ holds symlinks into archive/, so set permissions on the archive
# files and on every parent directory.
chmod 0755 /etc/letsencrypt/live
chmod 0755 /etc/letsencrypt/archive
chmod 0755 /etc/letsencrypt/live/coder.example.com
chmod 0755 /etc/letsencrypt/archive/coder.example.com
# Public certificate files: world-readable
chmod 0644 /etc/letsencrypt/archive/coder.example.com/fullchain*.pem
chmod 0644 /etc/letsencrypt/archive/coder.example.com/chain*.pem
chmod 0644 /etc/letsencrypt/archive/coder.example.com/cert*.pem
# Private key: readable by the coder group only
chmod 0640 /etc/letsencrypt/archive/coder.example.com/privkey*.pem
chgrp coder /etc/letsencrypt/archive/coder.example.com/privkey*.pem
# Restart Coder to load the renewed certificate
systemctl restart coder
EOF
sudo chmod +x /etc/letsencrypt/renewal-hooks/deploy/restart-coder.sh
```

!!! note
    The hook runs `chgrp coder`, so it needs the `coder` group, which the Coder package creates in Step 8. Run the hook and test renewal after Step 8, as described in [Fix certificate permissions and test renewal](#fix-certificate-permissions-and-test-renewal).

### Moving an existing DNS name

If you're moving an existing name to the new server, update its A record (and the wildcard's) once the server is ready. DNS-01 doesn't depend on where the A record points, so you can get the certificate before the cutover.

## Step 7: Install Terraform

Coder tries to install Terraform on first start, but that fails because of a bug ([coder/coder#24578](https://github.com/coder/coder/issues/24578)). Install Terraform first.

```bash
# Prerequisites
sudo apt-get update && sudo apt-get install -y gnupg software-properties-common

# HashiCorp's GPG key
wget -O- https://apt.releases.hashicorp.com/gpg | \
  gpg --dearmor | \
  sudo tee /usr/share/keyrings/hashicorp-archive-keyring.gpg > /dev/null

# HashiCorp's apt repository
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] \
  https://apt.releases.hashicorp.com \
  $(grep -oP '(?<=UBUNTU_CODENAME=).*' /etc/os-release || lsb_release -cs) main" | \
  sudo tee /etc/apt/sources.list.d/hashicorp.list

# Install Terraform
sudo apt-get update
sudo apt-get install -y terraform

# Verify
terraform --version
```

## Step 8: Install Coder

### Install the package

Install the latest release's `.deb` from GitHub. The templates need Coder 2.39 or later. The `install.sh` script has failed to resolve the version at times; the `.deb` is more reliable:

```bash
CODER_VERSION=$(curl -fsSL "https://api.github.com/repos/coder/coder/releases/latest" | \
  jq -r '.tag_name' | tr -d v)
curl -fsSL -o /tmp/coder.deb \
  "https://github.com/coder/coder/releases/download/v${CODER_VERSION}/coder_${CODER_VERSION}_linux_amd64.deb"
sudo apt-get install -y /tmp/coder.deb
```

This installs the `coder` binary, a `coder` system user and group, and the `coder` systemd service.

### Configure the service

Edit `/etc/coder.d/coder.env`:

```bash
sudo vim /etc/coder.d/coder.env
```

#### Serve HTTPS on port 443

Coder terminates TLS itself, so you don't need a reverse proxy:

```bash
# Externally reachable URL
CODER_ACCESS_URL=https://coder.example.com

# Serve HTTPS directly on port 443
CODER_TLS_ENABLE=true
CODER_TLS_ADDRESS=0.0.0.0:443
CODER_TLS_CERT_FILE=/etc/letsencrypt/live/coder.example.com/fullchain.pem
CODER_TLS_KEY_FILE=/etc/letsencrypt/live/coder.example.com/privkey.pem

# Redirect HTTP on port 80 to HTTPS
CODER_HTTP_ADDRESS=0.0.0.0:80
CODER_REDIRECT_TO_ACCESS_URL=true

# Wildcard domain for workspace app URLs (needs *.coder.example.com in DNS and in the certificate)
CODER_WILDCARD_ACCESS_URL=*.coder.example.com

# PostgreSQL from Step 5; replace the password
CODER_PG_CONNECTION_URL=postgresql://coder:strongpasswordhere@localhost/coder?sslmode=disable

# Don't send usage data to Coder
CODER_TELEMETRY_ENABLE=false
```

#### Alternative: behind a reverse proxy

If a reverse proxy such as nginx or Caddy terminates TLS, or you're testing on a LAN, Coder can serve plain HTTP:

```bash
CODER_ACCESS_URL=http://coder.example.com:3000
CODER_HTTP_ADDRESS=0.0.0.0:3000
```

You still need `CODER_WILDCARD_ACCESS_URL` and a wildcard DNS record for workspace app URLs.

### Start Coder

```bash
sudo systemctl enable --now coder
sudo systemctl status coder
journalctl -u coder -f
```

### Allow Coder to delete workspace directories

Each workspace's home directory is a host directory, `/coder-workspaces/<owner>-<workspace>`. When a workspace is deleted, a Terraform destroy-time provisioner runs `sudo /usr/local/bin/coder-delete-workspace-dir` to remove it. Coder runs as the unprivileged `coder` user, and the systemd unit sets `NoNewPrivileges`, which blocks `sudo`. Override that, install the script from this repository, and allow `coder` to run only that script as root:

```bash
# Clone this repository; the later steps use it too
git clone https://github.com/ddev/coder-ddev ~/workspace/coder-ddev
REPO=~/workspace/coder-ddev

# Allow the coder service to use sudo
sudo mkdir -p /etc/systemd/system/coder.service.d/
printf '[Service]\nNoNewPrivileges=no\nCapabilityBoundingSet=CAP_SYSLOG CAP_IPC_LOCK CAP_NET_BIND_SERVICE CAP_SETUID CAP_SETGID CAP_AUDIT_WRITE CAP_DAC_OVERRIDE\n' \
  | sudo tee /etc/systemd/system/coder.service.d/allow-privileges.conf
sudo systemctl daemon-reload
sudo systemctl restart coder

# Install the script
sudo install -m 755 $REPO/scripts/coder-delete-workspace-dir.sh /usr/local/bin/coder-delete-workspace-dir

# Let the coder user run only that script as root
echo 'coder ALL=(root) NOPASSWD: /usr/local/bin/coder-delete-workspace-dir' \
  | sudo tee /etc/sudoers.d/coder-workspace-cleanup
sudo chmod 0440 /etc/sudoers.d/coder-workspace-cleanup
sudo visudo -c
```

The script deletes only a path of the form `/coder-workspaces/<name>`, where the name contains only letters, digits, `-` and `_`, so it can't be used to delete anything else.

Without this, deleting a workspace logs a permission error and leaves its directory behind. `scripts/cleanup-deleted-workspaces.sh` removes such leftovers; see [Orphaned workspace cleanup](operations-guide.md#orphaned-workspace-cleanup).

### Create the first admin user

Open `https://coder.example.com` and create the first user, which becomes the owner.

!!! warning "Use your GitHub username"
    If you'll sign in with GitHub later, give the first user your GitHub username (for example `rfay`). When a GitHub login's username is already taken, Coder creates a second account with a random suffix (for example `rfay-wanderingortiz8`), and that account isn't an owner.

    If `coder.env` already has the GitHub OAuth settings below when Coder first starts, you can skip the password account: the first user who signs in with GitHub becomes the owner.

### Log in with the CLI

On the machine where you manage templates, which can be your own computer:

```bash
coder login https://coder.example.com
```

### Configure GitHub OAuth

With GitHub OAuth, users sign in to the web UI and to `coder login` with GitHub, and you can limit sign-up to members of GitHub organizations.

#### Create a GitHub OAuth app

Create one OAuth app per Coder deployment, so a staging server and a production server never share credentials. Create it under your GitHub organization (**Organization settings → Developer settings → OAuth Apps → New OAuth App**), not your personal account; otherwise the authorization screen shows "by \<username\>" instead of your organization. Fill in:

- **Application name**: for example `Coder (coder.example.com)`
- **Homepage URL**: `https://coder.example.com`
- **Authorization callback URL**: `https://coder.example.com/api/v2/users/oauth2/github/callback`
- **Enable Device Flow**: leave unchecked (see the warning below)

Generate a client secret and note the **Client ID** and **Client Secret**.

DDEV has one app for `coder.ddev.com` and another for `staging-coder.ddev.com`, each with its own callback URL.

#### Add the OAuth settings to `coder.env`

Add to `/etc/coder.d/coder.env`:

```bash
# GitHub OAuth
CODER_OAUTH2_GITHUB_CLIENT_ID=your-client-id
CODER_OAUTH2_GITHUB_CLIENT_SECRET=your-client-secret

# Create accounts for new users on their first GitHub login
CODER_OAUTH2_GITHUB_ALLOW_SIGNUPS=true

# Only members of these GitHub organizations can sign up (comma-separated, no spaces)
CODER_OAUTH2_GITHUB_ALLOWED_ORGS=your-org,another-org

# Or allow any GitHub user (not recommended for a shared server):
# CODER_OAUTH2_GITHUB_ALLOW_EVERYONE=true
```

!!! warning "Don't enable device flow"
    Don't set `CODER_OAUTH2_GITHUB_DEVICE_FLOW=true` together with `CODER_OAUTH2_GITHUB_ALLOWED_ORGS`. Device flow doesn't request the `read:org` scope, so the organization check fails with a 403 and nobody can log in.

#### Restart Coder

```bash
sudo systemctl restart coder
```

The login page now offers GitHub, and `coder login` opens a browser for GitHub authentication.

If users see "Signups are disabled", `CODER_OAUTH2_GITHUB_ALLOW_SIGNUPS` is missing or Coder wasn't restarted after you added it:

```bash
grep ALLOW_SIGNUPS /etc/coder.d/coder.env
sudo systemctl restart coder
```

#### Fix a duplicate account

If you already have both a password account (`rfay`) and a GitHub account with a suffix (`rfay-wanderingortiz8`), rename them in PostgreSQL; Coder has no reliable way to rename users in the UI or API. First delete the password account, or rename it out of the way the same way, then:

```bash
sudo -u postgres psql coder -c "UPDATE users SET username='rfay' WHERE username='rfay-wanderingortiz8';"
sudo systemctl restart coder
```

### Access policy on coder.ddev.com

coder.ddev.com lets these GitHub organizations sign up:

- `ddev`, the DDEV organization.
- `coder-ddev-com`, the access list for individuals. Adding someone to it needs no Coder restart; see [User management](user-management.md#access-on-coderddevcom).
- The organizations of DDEV sponsors who give $100 or more per month. Every member of a sponsor's organization can sign in. In-kind sponsors (MacStadium, JetBrains) aren't included.

The list is `access/allowed-orgs.txt` in this repository. Once a day, `update-allowed-orgs` on each server reads it from `main`. If it changed, the script writes it to `/etc/coder.d/allowed-orgs.env` and restarts Coder. Workspaces keep running during the restart. If Coder doesn't start with the new list, the script puts the old one back.

Coder checks the organizations each time someone signs in with GitHub. Someone who is already signed in keeps their session until it expires.

To add or remove a sponsor organization:

1. Find the organization's name on the sponsor's GitHub profile, or ask them. Coder compares names case-sensitively, and `gh api orgs/<name> --jq .login` prints the exact spelling.
2. Open a PR that changes `access/allowed-orgs.txt`. CI checks that every organization exists. The file is public, so leave out sponsors who don't want to be named.
3. After the merge, wait for the daily run, or apply it now on staging-coder.ddev.com and coder.ddev.com:

    ```bash
    sudo systemctl start update-allowed-orgs
    journalctl -u update-allowed-orgs -n 20
    ```

4. Tell a new sponsor, using the [sponsor notification template](https://github.com/ddev/coder-ddev/blob/main/docs/content/self-hosting/coder-ddev-com/sponsor-notification.md).

Not every sponsor has a GitHub organization. Offer to invite their people one by one to `coder-ddev-com`, as [User management](user-management.md#access-on-coderddevcom) describes. Do the same for sponsors who don't want to be named.

#### Install the updater

Do this on staging-coder.ddev.com first. `$REPO` is the path of your coder-ddev clone.

```bash
sudo install -m 755 $REPO/scripts/update-allowed-orgs /usr/local/bin/
sudo install -m 644 $REPO/scripts/update-allowed-orgs.service /etc/systemd/system/
sudo install -m 644 $REPO/scripts/update-allowed-orgs.timer /etc/systemd/system/

# Make Coder read the script's file after coder.env, so its value wins
sudo mkdir -p /etc/systemd/system/coder.service.d/
printf '[Service]\nEnvironmentFile=-/etc/coder.d/allowed-orgs.env\n' \
  | sudo tee /etc/systemd/system/coder.service.d/allowed-orgs.conf
sudo systemctl daemon-reload

# Compare the server's current list with the repository. This changes nothing.
sudo update-allowed-orgs --check
```

If `--check` shows an organization that must not lose access, add it to `access/allowed-orgs.txt` with a PR first. Then apply the list and turn on the timer:

```bash
sudo update-allowed-orgs
sudo systemctl enable --now update-allowed-orgs.timer
systemctl list-timers update-allowed-orgs.timer
```

Sign in with GitHub to check it. Then set `CODER_OAUTH2_GITHUB_ALLOWED_ORGS=ddev,coder-ddev-com` in `/etc/coder.d/coder.env`. Coder uses that value only if `allowed-orgs.env` is missing.

### Fix certificate permissions and test renewal

Now that the `coder` group exists, run the deploy hook from Step 6 once to set the certificate permissions:

```bash
sudo /etc/letsencrypt/renewal-hooks/deploy/restart-coder.sh
```

Then test renewal:

```bash
sudo certbot renew --dry-run
```

"Congratulations, all simulated renewals succeeded" means the DNS credentials, hook and timer work.

## Step 9: Push the templates

Push the templates from a checkout of this repository on a machine where the `coder` CLI is logged in, such as the server's checkout from Step 8. The `make push-template-*` targets use the published `ddev/coder-ddev` image at the version in the `VERSION` file:

```bash
cd ~/workspace/coder-ddev
make push-template-freeform
make push-template-drupal-core
make push-template-drupal-contrib
```

- **freeform**: a multi-project workspace. It keeps `ddev-router` running so several DDEV projects can run in one workspace, each at its own URL.
- **drupal-core**: clones Drupal core, installs a site, and sets up the [amateescu/ddev-drupal-dev](https://github.com/amateescu/ddev-drupal-dev) add-on. Set up the seed cache in Step 10 first.
- **drupal-contrib**: for Drupal contrib modules and themes, using the [ddev/ddev-drupal-contrib](https://github.com/ddev/ddev-drupal-contrib) add-on.

`make push-all-templates` pushes these three and also `ci-lock`, an internal template that only the repository's CI uses (Step 13). `make deploy-all` also builds the image and pushes it to Docker Hub as `ddev/coder-ddev`, which only DDEV maintainers can do. To build and use your own image, and for template variables, versions and rollbacks, see the [Operations guide](operations-guide.md).

## Step 10: Set up the Drupal core seed cache (optional)

The `drupal-core` template starts new workspaces much faster with a seed cache on the host: a bare git clone of Drupal core. The template bind-mounts it read-only at `/home/coder-cache-seed`. When a new workspace starts, the startup script:

1. Creates an empty git repository and copies the cache's branches and tags in as `origin`'s. This is a local copy with no network traffic.
2. Fetches from `git.drupalcode.org` only the commits that are newer than the cache.
3. Checks out `main` (or the issue branch). If `git.drupalcode.org` can't be reached, it checks out from the cached refs.

Without the cache, every workspace downloads all of Drupal core's history.

### Create the cache

Run this as the user who will own the cache, not root:

```bash
git clone --bare https://git.drupalcode.org/project/drupal.git ~/cache/drupal-core-seed
```

The seed directory is the bare repository itself: no working tree, no DDEV project, no Composer files.

### Install the hourly update timer

`update-drupal-cache` fetches every branch and tag into the cache. Install it with its systemd units:

```bash
REPO=~/workspace/coder-ddev

sudo install -m 755 $REPO/drupal-core/scripts/update-drupal-cache /usr/local/bin/update-drupal-cache
sudo install -m 644 $REPO/drupal-core/scripts/drupal-cache-updater.service /etc/systemd/system/
sudo install -m 644 $REPO/drupal-core/scripts/drupal-cache-updater.timer /etc/systemd/system/

# The service runs as YOURUSER; set it to the cache's owner
sudo sed -i "s/User=YOURUSER/User=$(whoami)/" /etc/systemd/system/drupal-cache-updater.service

sudo systemctl daemon-reload
sudo systemctl enable --now drupal-cache-updater.timer
systemctl list-timers drupal-cache-updater.timer
```

If the cache isn't at `~/cache/drupal-core-seed` of that user, edit `/etc/systemd/system/drupal-cache-updater.service` and change `ExecStart` to `/usr/local/bin/update-drupal-cache --seed-dir /your/cache/path`.

Each fetch adds a pack file, and `update-drupal-cache` runs `git gc --auto` in the foreground to combine them. Older versions of the script let gc start in the background, where systemd stopped it when the script exited, so the cache grew without limit. If `git -C ~/cache/drupal-core-seed count-objects -vH` shows more than about 50 packs, reinstall the script and its service as above, then run `git -C ~/cache/drupal-core-seed gc` once.

To refresh the cache by hand:

```bash
/usr/local/bin/update-drupal-cache   # add --seed-dir /your/cache/path if needed

# Or through systemd, with the output in the journal
sudo systemctl start drupal-cache-updater.service
journalctl -u drupal-cache-updater.service -f
```

### Point the template at the cache

The template's `cache_path` variable is the cache's path on the host. The Makefile sets it from `DRUPAL_CACHE_PATH`, which defaults to `~/cache/drupal-core-seed` in the home directory of whoever runs `make`. If your cache is elsewhere, or you push from another account:

```bash
make push-template-drupal-core DRUPAL_CACHE_PATH=/your/cache/path
```

### Check that workspaces use the cache

The setup log, `/tmp/drupal-setup.log` inside the workspace, shows which path the startup script took:

- `Initialising Drupal core repo (bare cache + origin delta)...`: the bare cache was used.
- `Cloning Drupal core (with reference from cache seed)...`: an old non-bare cache was used with `git clone --reference`.
- `Cloning Drupal core...`: no cache was found at `cache_path`, so the workspace cloned everything.

If the cache isn't used:

- Check that it's a bare repository: `git -C ~/cache/drupal-core-seed rev-parse --is-bare-repository` prints `true`.
- Check that the pushed template's `cache_path` matches the cache's path.

### Replace an older cache

Older setups used a non-bare clone, or a `joachim-n/drupal-core-development-project` layout with the clone in `repos/drupal/`. Replace either with a bare clone:

```bash
mv ~/cache/drupal-core-seed ~/cache/drupal-core-seed.bak
git clone --bare https://git.drupalcode.org/project/drupal.git ~/cache/drupal-core-seed
# Once new workspaces use the cache:
rm -rf ~/cache/drupal-core-seed.bak
```

If the old layout had a running DDEV project, run `ddev stop --remove-data` in it first. Reinstall `update-drupal-cache` and its units as above if they predate the bare cache.

If an update fails, run the fetch by hand to see the error, or clone the cache again:

```bash
git -C ~/cache/drupal-core-seed fetch --prune origin '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*'
```

## Step 11: Set up Discord notifications

Coder can send notifications, such as new sign-ups, workspace creation and deletion, and failed autobuilds, to a webhook. `scripts/coder-discord-relay` is a small service that turns Coder's webhook payload into Discord messages.

### Create a Discord webhook

In Discord, open the channel's **Edit Channel → Integrations → Webhooks → New Webhook** and copy the webhook URL. Treat the URL as a secret.

### Install the relay

The shipped unit runs the relay as `rfay`, the admin account on coder.ddev.com; change `User=` to your own account.

```bash
REPO=~/workspace/coder-ddev

sudo install -m 755 $REPO/scripts/coder-discord-relay /usr/local/bin/

sudo tee /etc/coder-discord-relay.env > /dev/null <<'EOF'
DISCORD_WEBHOOK_URL=https://discord.com/api/webhooks/YOUR_WEBHOOK_URL_HERE
LISTEN_PORT=9876
EOF
sudo chmod 600 /etc/coder-discord-relay.env

sudo install -m 644 $REPO/scripts/coder-discord-relay.service /etc/systemd/system/
sudo sed -i "s/^User=rfay$/User=$(whoami)/" /etc/systemd/system/coder-discord-relay.service
sudo systemctl daemon-reload
sudo systemctl enable --now coder-discord-relay

# Prints "coder-discord-relay ok"
curl -s http://localhost:9876/
```

### Send Coder's notifications to the relay

Add to `/etc/coder.d/coder.env`:

```bash
CODER_NOTIFICATIONS_METHOD=webhook
CODER_NOTIFICATIONS_WEBHOOK_ENDPOINT=http://localhost:9876/
```

Then restart Coder:

```bash
sudo systemctl restart coder
```

### Choose the events

- **Delivery method** (admin): at `https://coder.example.com/deployment/notifications?tab=events`, set the events you want to use the webhook method.
- **Per-user preferences**: at `https://coder.example.com/settings/notifications`. Some events, such as **Workspace Created**, are off by default and must be turned on here; the deployment page only sets how an event is delivered.

Useful events:

- **User account created**: any user signs up. On by default for admins.
- **Workspace Created**: you or another user creates a workspace. Turn it on in `/settings/notifications`.
- **Workspace Deleted**.
- **Workspace Autobuild Failed** and **Workspace Marked as Dormant**.

### Test the relay

```bash
curl -X POST http://localhost:9876/ \
  -H "Content-Type: application/json" \
  -d '{"title":"Test","body":"Relay is working"}'
```

The channel shows a **Test** message.

### How the relay behaves

- It listens on `127.0.0.1` only.
- Logs: `sudo journalctl -u coder-discord-relay -q -f`.
- Workspace and user events get a compact message, with workspaces shown as `<owner>/<workspace>`. Other events use Coder's title.
- Coder sends one webhook call per recipient of an event, for example one per admin. The relay drops repeats of the same event and labels within 30 seconds, so Discord gets one message.
- If you regenerate the Discord webhook URL, update `/etc/coder-discord-relay.env` and restart the relay.
- `scripts/workspace-lifecycle-cleanup.sh` (Step 14) also posts to the relay when it emails an owner about an idle workspace, as **Workspace deletion threatened**. The later deletion shows up as Coder's own **Workspace Deleted** event.

## Step 12: Set up Icinga2 monitoring

DDEV's servers are monitored by `monitor.ddev.com` with Icinga2. This step connects a new server to it as an agent; use it as a model if you run your own Icinga2 master.

See also the [DDEV test machine setup docs](https://docs.ddev.com/en/stable/developers/buildkite-testmachine-setup/) and [maintainer-info monitoring](https://github.com/ddev/maintainer-info/blob/main/topics/monitoring.md) (private repository).

### Install Icinga2 and the monitoring plugins

```bash
sudo apt-get install -y icinga2 icinga2-bin icinga2-common icinga2-doc \
  monitoring-plugins monitoring-plugins-basic monitoring-plugins-common \
  monitoring-plugins-contrib monitoring-plugins-standard \
  libmonitoring-plugin-perl nmon
```

### Generate a ticket on monitor.ddev.com

```bash
sudo icinga2 pki ticket --cn <new-server-hostname>
```

Copy the ticket for the next step.

### Run the node wizard on the new server

```bash
sudo icinga2 node wizard
```

Answer the prompts:

| Prompt | Answer |
| ------ | ------ |
| Agent/satellite setup? | `Y` (default) |
| Common name (CN) | `<new-server-hostname>` (for example `staging-coder.ddev.com`) |
| Parent endpoint CN | `monitor.ddev.com` |
| Establish connection to parent? | `Y` (default) |
| Parent endpoint host | `monitor.ddev.com` |
| Parent endpoint port | Enter (default 5665) |
| Add more endpoints? | `N` (default) |
| Parent zone name | `master` (default) |
| Request ticket | the ticket from above |
| Accept config from parent? | `y` |
| Accept commands from parent? | `y` |

Then restart Icinga2:

```bash
sudo systemctl restart icinga2
```

### Add the host in Icinga Director

In Icinga Director at [monitor.ddev.com/icingaweb2](https://monitor.ddev.com/icingaweb2):

1. Clone the `coder.ddev.com` host.
2. Set the name and address to the new server's hostname.
3. Deploy the configuration.

The host appears on the dashboard once the agent connects and the deployment finishes.

## Step 13: Configure GitHub Actions CI

The coder-ddev repository tests every pull request and push to `main`, and nightly, against `staging-coder.ddev.com`. You need this step only for that repository or a fork with its own staging server. The workflows:

- `validate.yml`: `terraform validate`, `terraform test` and `terraform fmt -check` for each template. No credentials.
- `staging-push.yml`: pushes `drupal-core` and `freeform` to staging with `--activate=false`, to check that Coder accepts them.
- `integration-test.yml`, `drupal-integration-test.yml`, `drupal-contrib-integration-test.yml`: create real workspaces on staging, check them, and delete them. They run on GitHub-hosted runners and reach staging through the Coder API.
- `ci-reap.yml`: every 15 minutes, deletes CI workspaces and template versions that a cancelled or failed run left behind.

The integration workflows also contain jobs for a self-hosted runner labelled `sysbox` on the staging server. Those jobs are disabled (`if: false`); the header of `integration-test.yml` describes how to register runners if you turn them on again.

### Create the CI user on staging

```bash
# Random, discarded password; see the note in Step 14 about --login-type none
coder users create --email ci@staging-coder.ddev.com --username ci-bot \
  --login-type password --password "$(openssl rand -base64 36)" > /dev/null
coder users edit-roles ci-bot --roles template-admin --yes
coder organizations members edit-roles ci-bot organization-template-admin
coder tokens create --user ci-bot --name ci --lifetime 8760h
```

The site role `template-admin` lets `ci-bot` push templates and create workspaces. The organization role `organization-template-admin` lets it read provisioner jobs. When `coder create` fails in the server-side Terraform step, the CLI often prints only `initialize terraform: exit status 1`; the workflows' "Show provisioner errors if workspace creation failed" step (`scripts/ci-show-provisioner-errors.sh`) then fetches the failed job's logs to show the real error. Without the organization role, that step can only print a warning.

DDEV stores the token in 1Password at `op://test-secrets/TEST_CODER_SESSION_TOKEN/credential`, where the workflows read it.

### Push the `ci-lock` template

The integration jobs share the staging server through `scripts/ci-acquire-staging-lock.sh`, which claims one of a fixed set of lock-slot workspaces created from the `ci-lock` template. No workflow pushes that template, so push it before the first run. Log in as a template admin (for example `ci-bot`) and push all templates:

```bash
coder login https://staging-coder.ddev.com
make push-all-templates
```

Without it, `ci-acquire-staging-lock.sh` fails with "no 'ci-lock' template found".

### GitHub repository configuration

In **GitHub → Settings → Secrets and variables → Actions**, add:

**Secrets:**

| Name | Value |
| --- | --- |
| `OP_SERVICE_ACCOUNT_TOKEN` | 1Password service account token with read access to the `test-secrets` vault |

**Variables:**

| Name | Value |
| --- | --- |
| `TEST_CODER_URL` | `https://staging-coder.ddev.com` |
| `DRUPAL_TEST_ISSUE_FORK` | A Drupal core issue number (see below); default `3551920` |
| `CI_LOCK_SLOTS` | Maximum number of CI workspaces on staging at once (see below); default `2` |
| `CONTRIB_TEST_PROJECT`, `CONTRIB_TEST_ISSUE_FORK`, `CONTRIB_TEST_DRUPAL_VERSION` | Optional: a contrib module and issue for the contrib issue-fork test, which is skipped without `CONTRIB_TEST_ISSUE_FORK` |
| `CONTRIB_TEST_GITLAB_PROJECT`, `CONTRIB_TEST_GITLAB_ISSUE_FORK`, `CONTRIB_TEST_GITLAB_DRUPAL_VERSION` | Optional: the same for a project whose issues are on GitLab |

### Tune how many CI workspaces run at once

Each integration job creates a Sysbox workspace on the one staging server. Before it does, `scripts/ci-acquire-staging-lock.sh` claims one of `ci-slot-1` to `ci-slot-N` and waits while all of them are held. The header comments of that script and of `ci-lock/template.tf` describe the mechanism.

`N` is the `CI_LOCK_SLOTS` variable, 2 when unset. Changing it takes effect on the next run, with no code change or redeploy.

- **Raise it** if staging has spare CPU and memory and jobs spend a long time waiting for a slot.
- **Lower it** if jobs fail with agent connection errors (for example "Agent doesn't exist with that id") because staging is overloaded. Each workspace can use up to 8 GB of memory by default; size `N` against the server's cores and memory.

### Choose the test issues

Three jobs create a workspace from a real issue fork and check that the site comes up. Set only the project and issue number. The workflows look up the branch.

| Job | Variables | Where the project's issues must be |
| --- | --- | --- |
| Drupal core | `DRUPAL_TEST_ISSUE_FORK` | drupal.org |
| Contrib | `CONTRIB_TEST_PROJECT`, `CONTRIB_TEST_ISSUE_FORK` | drupal.org |
| Contrib, GitLab | `CONTRIB_TEST_GITLAB_PROJECT`, `CONTRIB_TEST_GITLAB_ISSUE_FORK` | GitLab |

The two contrib jobs cover different ways to look up an issue. Projects move their issues from drupal.org to GitLab over time, so check where the issue page opens before you choose. The contrib job fails if its project has moved. Choose another project when that happens.

For every job, pick an issue that:

- Has an issue fork at `git.drupalcode.org/issue/{project}-{number}`, with a branch named `{number}-...`.
- Has a branch that is only a few commits behind its target branch. An old branch can fail for reasons that have nothing to do with the templates.
- Changes a few files (fewer than about 10) and no database schema.

Also check the Drupal version:

- **Core:** the workflow reads the version from the issue, and uses 12 for `main`. Pick an issue and a merge request that target `main`.
- **Contrib:** the workspace uses Drupal 11 unless you set `CONTRIB_TEST_DRUPAL_VERSION` or `CONTRIB_TEST_GITLAB_DRUPAL_VERSION`. The issue branch must support that version.

An issue can stay in use after it is closed or merged, as long as its branch still exists and installs. For the GitLab job, prefer a number that drupal.org uses for unrelated content, such as `ui_icons` issue `3591879`. The job then also checks that the workspace doesn't link to the wrong page.

## Step 14: Set up workspace lifecycle cleanup

A stopped workspace keeps its Docker volumes, including a multi-GB `*-dind-cache` volume, until it's deleted, so idle workspaces slowly fill `/data`. `scripts/workspace-lifecycle-cleanup.sh` emails the owners of idle workspaces and deletes the workspaces if they stay idle. By default it sends the notice after 7 idle days and deletes 7 days after the notice (`NOTIFY_DAYS`, `DELETE_AFTER_DAYS`); a systemd timer runs it daily.

!!! warning "The email is written for coder.ddev.com"
    The notice's subject and text name coder.ddev.com, and `MAILGUN_FROM` and `ANNOUNCE_URL` default to DDEV addresses. On another server, edit the email in the script and set those variables in the env file below. Sending needs a [Mailgun](https://www.mailgun.com) account.

DDEV runs this on coder.ddev.com only. Staging's workspaces belong almost entirely to `ci-bot`, which the default `EXCLUDE_OWNERS` skips, and a dry run against production already shows what the policy would do. If staging ever collects real users' workspaces, repeat these steps there with its own `workspace-janitor` account and a verified Mailgun domain.

### Raise the server's maximum admin token lifetime

`workspace-janitor` gets the `owner` role, so its token lifetime is limited by `CODER_MAX_ADMIN_TOKEN_LIFETIME` (default `168h`, one week), not by `CODER_MAX_TOKEN_LIFETIME`, which applies only to other users. A token that expires every week doesn't suit an unattended timer, so raise the limit before you create the token. Add to `/etc/coder.d/coder.env`:

```bash
CODER_MAX_ADMIN_TOKEN_LIFETIME=8760h
```

Then restart Coder:

```bash
sudo systemctl restart coder
```

### Create the `workspace-janitor` account and token

The script lists and deletes every user's workspaces, which needs the `owner` role; without a Premium license there's no narrower role.

Coder has deprecated `--login-type none` in favour of `--service-account`, so the account gets a random password that nobody keeps instead. That works on every Coder edition. `coder users create` prints the password, so discard its output. Create the token after any password change, because changing the password revokes the account's tokens.

```bash
coder users create --username workspace-janitor \
  --email workspace-janitor@example.com \
  --full-name "Workspace Lifecycle Janitor" \
  --login-type password --password "$(openssl rand -base64 36)" > /dev/null

coder users edit-roles workspace-janitor --roles owner --yes

coder tokens create -u workspace-janitor --name workspace-lifecycle-cleanup --lifetime 8760h
```

Copy the printed token for the env file below. [Automated idle workspace cleanup](operations-guide.md#automated-idle-workspace-cleanup) explains why a dedicated account is used instead of a personal token.

### Install the cleanup service

The shipped unit runs as `rfay`, the admin account on coder.ddev.com. It needs no special privileges, only `coder`, `curl`, `jq` and read access to the env file. The commands below use your own account; use another one if you prefer.

```bash
REPO=~/workspace/coder-ddev

sudo install -m 755 $REPO/scripts/workspace-lifecycle-cleanup.sh /usr/local/bin/workspace-lifecycle-cleanup

# State directory
sudo mkdir -p /var/lib/workspace-lifecycle-cleanup
sudo chown "$(whoami):" /var/lib/workspace-lifecycle-cleanup

# Env file: fill in the janitor token and the Mailgun API key and domain.
sudo tee /etc/workspace-lifecycle-cleanup.env > /dev/null <<'EOF'
CODER_URL=https://coder.example.com
CODER_SESSION_TOKEN=REPLACE_WITH_WORKSPACE_JANITOR_TOKEN
MAILGUN_API_KEY=REPLACE_WITH_MAILGUN_KEY
MAILGUN_DOMAIN=coder.example.com
STATE_FILE=/var/lib/workspace-lifecycle-cleanup/state.json
EOF
sudo chmod 600 /etc/workspace-lifecycle-cleanup.env
# The service user reads it for the dry run below
sudo chown "$(whoami):" /etc/workspace-lifecycle-cleanup.env

# systemd service and timer
sudo install -m 644 $REPO/scripts/workspace-lifecycle-cleanup.service /etc/systemd/system/
sudo install -m 644 $REPO/scripts/workspace-lifecycle-cleanup.timer /etc/systemd/system/
sudo sed -i "s/^User=rfay$/User=$(whoami)/" /etc/systemd/system/workspace-lifecycle-cleanup.service
sudo systemctl daemon-reload
sudo systemctl enable --now workspace-lifecycle-cleanup.timer
```

On coder.ddev.com, the Mailgun key is in the shared DDEV 1Password vault, item "Mailgun", field "coder.ddev.com sending api key", and `coder.ddev.com` is already a verified Mailgun sending domain.

### Test it

```bash
# Dry run; sends nothing and deletes nothing
bash -c 'set -a; source /etc/workspace-lifecycle-cleanup.env; set +a; /usr/local/bin/workspace-lifecycle-cleanup'

# Or run the real service once
sudo systemctl start workspace-lifecycle-cleanup.service
sudo journalctl -u workspace-lifecycle-cleanup -q -n50
```

### Notes

- `coder` reads `CODER_URL` and `CODER_SESSION_TOKEN` from the environment, so the service user doesn't need a `coder login` session.
- The timer runs daily at 06:17 server time, plus a random delay of up to 5 minutes. `systemctl list-timers workspace-lifecycle-cleanup.timer` shows the next run.
- If you replace the `workspace-janitor` token, update `/etc/workspace-lifecycle-cleanup.env`. Each run reads it again, so nothing needs restarting.

## Step 15: Restart workspaces after a host reboot

When the host reboots, Docker restarts each running workspace container by itself, but Sysbox doesn't redo the container's user-namespace ID mapping. Inside those containers, files from the image are owned by `nobody` (65534), so `sudo` fails with `/usr/bin/sudo must be owned by uid 0 and have the setuid bit set` and the workspace shows `start_error`. A plain `docker restart` without a reboot doesn't cause this.

`coder restart` recreates the container, which fixes it. `scripts/restart-workspaces-after-boot.sh` does that for every running workspace at boot, using the `workspace-janitor` token and env file from Step 14. Like the cleanup service, its unit runs as `rfay`; change that to your account.

```bash
REPO=~/workspace/coder-ddev

sudo install -m 755 $REPO/scripts/restart-workspaces-after-boot.sh /usr/local/bin/restart-workspaces-after-boot
sudo install -m 644 $REPO/scripts/restart-workspaces-after-boot.service /etc/systemd/system/
sudo sed -i "s/^User=rfay$/User=$(whoami)/" /etc/systemd/system/restart-workspaces-after-boot.service
sudo systemctl daemon-reload
sudo systemctl enable restart-workspaces-after-boot.service
```

Enable it without `--now`; it only needs to run at the next boot. To see which workspaces it would restart, run it without `--force`:

```bash
bash -c 'set -a; source /etc/workspace-lifecycle-cleanup.env; set +a; /usr/local/bin/restart-workspaces-after-boot'
```

After a reboot, `sudo journalctl -u restart-workspaces-after-boot -q` shows what it restarted.

## Troubleshooting

Coder doesn't start:

```bash
journalctl -u coder -n50
# Check that CODER_ACCESS_URL is set and reachable,
# and that PostgreSQL is running if you use CODER_PG_CONNECTION_URL
```

Workspace containers fail to start:

```bash
sysbox-runc --version            # Sysbox is installed
sudo systemctl status sysbox     # its services are running
docker info | grep -i runtimes   # sysbox-runc is a Docker runtime
```

Docker doesn't answer inside a workspace:

```bash
# Inside the workspace
docker ps
tail -50 /tmp/dockerd.log
```

See [Troubleshooting](troubleshooting.md) for more.
