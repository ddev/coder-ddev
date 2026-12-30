FROM ubuntu:24.04

# Install curl and wget (required for Coder agent download)
# Also install passwd package which contains useradd command
# Install sudo so coder user can run privileged commands in startup script
RUN apt-get update && \
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  apt-transport-https \
  aspell \
  aspell-en \
  autojump \
  bash-completion \
  bc \
  bsdextrautils \
  build-essential \
  ca-certificates \
  curl \
  default-mysql-client \
  direnv \
  dnsutils \
  etckeeper \
  expect \
  file \
  fzf \
  git \
  gnupg \
  htop \
  httpie \
  inetutils-ping \
  iproute2 \
  less \
  locales \
  lsb-release \
  lsof \
  make \
  nano \
  net-tools \
  netcat-openbsd \
  openssh-client \
  passwd \
  postgresql-client \
  psmisc \
  rsync \
  socat \
  software-properties-common \
  sudo \
  telnet \
  tmux \
  traceroute \
  unzip \
  vim \
  wget \
  zip \
  zstd && \
  # Generate locale
  locale-gen en_US.UTF-8 && \
  rm -rf /var/lib/apt/lists/* && \
  # Configure sudo for coder user (passwordless sudo for all commands)
  # Allow DEBIAN_FRONTEND environment variable
  echo "Defaults env_keep += \"DEBIAN_FRONTEND\"" >> /etc/sudoers.d/coder && \
  echo "coder ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers.d/coder && \
  chmod 0440 /etc/sudoers.d/coder

# Rename ubuntu user (UID 1000) to coder and update home directory
# Ubuntu base image already has a user with UID 1000, so we rename it
RUN if id -u ubuntu > /dev/null 2>&1; then \
  usermod -l coder -d /home/coder -m ubuntu && \
  groupmod -n coder ubuntu && \
  chown -R coder:coder /home/coder; \
  elif ! id -u coder > /dev/null 2>&1; then \
  useradd -m -u 1000 -s /bin/bash coder; \
  fi

# Install additional utilities
RUN apt-get update && \
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  bubblewrap \
  python3 \
  python3-websocket \
  jq \
  bzip2 \
  yamllint && \
  rm -rf /var/lib/apt/lists/*

# Install Node.js 24.x LTS via NodeSource
RUN curl -fsSL https://deb.nodesource.com/setup_24.x | bash - && \
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends nodejs && \
  rm -rf /var/lib/apt/lists/* && \
  # Verify Node.js installation
  node --version && \
  npm --version


# Create system-wide PATH configuration for non-interactive shells
# This ensures ~/.local/bin is in PATH even for scripts and non-interactive shells
USER root
RUN echo 'export PATH="/home/coder/.local/bin:$PATH"' > /etc/profile.d/coder-path.sh && \
  chmod 644 /etc/profile.d/coder-path.sh && \
  # Also add to /etc/environment for systemd and other services
  (grep -q "/home/coder/.local/bin" /etc/environment || \
  sed -i 's|^PATH=.*|PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/home/coder/.local/bin"|' /etc/environment || \
  echo 'PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/home/coder/.local/bin"' >> /etc/environment) && \
  # Ensure PATH is exported in non-interactive shells
  echo 'export PATH="/home/coder/.local/bin:$PATH"' >> /etc/bash.bashrc
USER coder


RUN npm install -g typescript 2>/dev/null || \
  echo "Warning: npm global installation failed"


# Install Docker CLI (for Docker-in-Docker)
# We install from the official Docker repository
USER root
RUN mkdir -p /etc/apt/keyrings && \
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg --yes && \
  echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
  noble stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null && \
  apt-get update && \
  # Install full Docker Daemon (docker-ce) and systemd for Sysbox
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
  docker-ce \
  docker-ce-cli \
  containerd.io \
  docker-buildx-plugin \
  docker-compose-plugin \
  systemd \
  systemd-sysv && \
  rm -rf /var/lib/apt/lists/* && \
  # Enable Docker service
  systemctl enable docker

# Install GitHub CLI
RUN mkdir -p /etc/apt/keyrings && \
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    -o /etc/apt/keyrings/githubcli-archive-keyring.gpg && \
  chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg && \
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
    > /etc/apt/sources.list.d/github-cli.list && \
  apt-get update && \
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends gh && \
  rm -rf /var/lib/apt/lists/*

# Install ngrok
# https://ngrok.com/download/linux
RUN curl -fsSL https://ngrok-agent.s3.amazonaws.com/ngrok.asc \
    -o /etc/apt/keyrings/ngrok.asc && \
  echo "deb [signed-by=/etc/apt/keyrings/ngrok.asc] https://ngrok-agent.s3.amazonaws.com buster main" \
    > /etc/apt/sources.list.d/ngrok.list && \
  apt-get update && \
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ngrok && \
  rm -rf /var/lib/apt/lists/*

# Install cloudflared
# https://pkg.cloudflare.com/
RUN mkdir -p /usr/share/keyrings && \
  curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg \
    -o /usr/share/keyrings/cloudflare-main.gpg && \
  echo "deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared noble main" \
    > /etc/apt/sources.list.d/cloudflared.list && \
  apt-get update && \
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends cloudflared && \
  rm -rf /var/lib/apt/lists/*

# Install Terraform, for this repo's `make validate`, `make test-templates`
# and `terraform fmt`
# https://developer.hashicorp.com/terraform/install#linux
RUN curl -fsSL https://apt.releases.hashicorp.com/gpg | gpg --dearmor -o /etc/apt/keyrings/hashicorp.gpg --yes && \
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com noble main" \
    > /etc/apt/sources.list.d/hashicorp.list && \
  apt-get update && \
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends terraform && \
  rm -rf /var/lib/apt/lists/*

# Install DDEV using official package installation method
# https://docs.ddev.com/en/stable/users/install/ddev-installation/#ddev-installation-linux
USER root
RUN curl -fsSL https://pkg.ddev.com/apt/gpg.key | gpg --dearmor -o /etc/apt/keyrings/ddev.gpg --yes && \
  chmod a+r /etc/apt/keyrings/ddev.gpg && \
  echo "deb [signed-by=/etc/apt/keyrings/ddev.gpg] https://pkg.ddev.com/apt/ * *" > /etc/apt/sources.list.d/ddev.list && \
  apt-get update && \
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ddev && \
  rm -rf /var/lib/apt/lists/*

# Wrapper so system tools (e.g. phpcs) can invoke PHP via DDEV
RUN printf '#!/usr/bin/env bash\nddev php "$@"\n' > /usr/local/bin/php && \
  chmod +x /usr/local/bin/php

RUN mkdir -p /home/linuxbrew/.linuxbrew && chown -R coder:coder /home/linuxbrew/

# Homebrew's cache must live on the same filesystem as the Cellar
# (/home/linuxbrew/.linuxbrew) to avoid cross-device link (EXDEV) errors when
# brew hardlinks a downloaded bottle from cache into the Cellar. At runtime,
# /home/linuxbrew is mounted as a persistent per-workspace volume (see each
# template's template.tf), so this path stays on the same filesystem as the
# Cellar across workspace restarts too.
ENV HOMEBREW_CACHE=/home/linuxbrew/.cache/Homebrew

USER coder
RUN /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
COPY homebrew-packages /usr/local/share/coder-ddev/homebrew-packages
RUN mkdir -p "$HOMEBREW_CACHE" && \
  xargs /home/linuxbrew/.linuxbrew/bin/brew install < /usr/local/share/coder-ddev/homebrew-packages

USER root
# Identifies this Homebrew build. install-homebrew-packages compares the copy in
# the image with the one in the workspace's volume to notice a new image.
RUN date +%s > /usr/local/share/coder-ddev/homebrew-build && \
  install -d -o coder -g coder /home/linuxbrew/.coder-ddev && \
  install -o coder -g coder -m 644 /usr/local/share/coder-ddev/homebrew-build /home/linuxbrew/.coder-ddev/
# Every process in the workspace gets this PATH, including ones no shell
# started: the Coder agent, its apps, tmux and Claude Code's Bash tool.
# ~/.bashrc returns early in non-interactive shells, so its PATH lines don't
# reach those. Homebrew stays last, so its formulas never shadow system tools.
ENV PATH="/home/coder/.local/bin:/home/coder/.npm-global/bin:${PATH}:/home/linuxbrew/.linuxbrew/bin"
# Kept for scripts that reset PATH to the system default.
RUN ln -sf /home/linuxbrew/.linuxbrew/bin/yq /usr/local/bin/yq

# Each template's startup script runs this, see the file.
COPY install-homebrew-packages /usr/local/bin/install-homebrew-packages

# Copy scripts last — changes here are frequent and should not bust the
# expensive layers above (Node, Docker, DDEV, Homebrew).
USER root
COPY --chown=coder:coder scripts /home/coder-files
RUN chmod 644 /home/coder-files/WELCOME.txt && \
  chmod 644 /home/coder-files/.vscode/settings.json && \
  chmod 644 /home/coder-files/.gitconfig && \
  chmod 644 /home/coder-files/.gitignore_global && \
  chmod 755 /home/coder-files/.ddev/commands/host/launch && \
  chmod 755 /home/coder-files/.ddev/commands/host/coder-routes && \
  chmod 755 /home/coder-files/ssh-agent-relay/connect && \
  chmod 644 /home/coder-files/ssh-agent-relay/bashrc.sh

USER coder
RUN ddev --version && \
  docker --version && \
  terraform version && \
  /home/linuxbrew/.linuxbrew/bin/go version && \
  yq --version
