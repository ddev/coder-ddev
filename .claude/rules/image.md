---
paths:
  - "image/**"
  - "VERSION"
---

# Workspace image

- `image/scripts/` goes to `/home/coder-files/` in the image, because the `/home/coder` volume hides anything the image puts there. Each template's startup script copies the files it needs by name, some only when they don't exist yet, so a new file also needs a copy step in each `template.tf`. Only `freeform` copies a whole directory, `.ddev/commands/host/`.
- Add packages to `image/homebrew-packages`, not the Dockerfile: on each workspace start, `image/install-homebrew-packages` installs the listed packages that an existing `/home/linuxbrew` volume lacks, and upgrades the rest (except `claude-code@latest`) when the image has a new Homebrew build
- Workspaces run no init system, so `systemctl` doesn't work in them. The startup script starts `dockerd`.
- `image/scripts/.ddev/commands/host/launch` is the `ddev launch` override that only `freeform` installs. `drupal-core` and `drupal-contrib` write their own `launch` in `template.tf`, so change all three when they should behave the same. The image version reads the project's `coder-routes` Traefik config. With `DDEV_DEBUG` or `DDEV_VERBOSE`, it prints `FULLURL <url>` and exits, as stock ddev does for tools.
