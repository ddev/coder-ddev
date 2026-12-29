---
paths:
  - "drupal-core/**"
  - "drupal-contrib/**"
  - "freeform/**"
  - "ci-lock/**"
  - "modules/**"
  - "shared/**"
  - "docs/*.html"
  - "docs/*.js"
---

# Terraform templates

## Coder Parameter Gotchas

- **Never change an existing `coder_parameter`'s `type` in place; give it a new `name`.** The provider checks the incoming value against `type` before any `locals` run, so a `try(tobool(...), false)` fallback can't rescue an old value. Every bookmarked deep link, cached `docs/*.html` page or open tab that still sends one then fails with `Error: Parameter value is not of type "bool"`, also in the Coder UI's live preview.
- **`terraform test` can't catch that.** `mock_provider "coder"` replaces the `coder_parameter` data source, type validation included, so a stale value passes locally and in CI.
- **When a parameter's type or allowed values change, grep `docs/*.html` and `docs/*.js` for the old values** and update them in the same PR. They build deep links (`?param.<name>=<value>`), and `make check-doc-params` catches only renamed and removed parameters, not types, values, or a link to the wrong template.

## Shared Terraform Assets

`modules/` and `shared/` are copied into each template directory, because `coder templates push` and CI see only one directory. `modules/claude-self-hosted-runner` goes into `freeform` only.

- Edit only the originals. The next sync overwrites the copies in `<template>/`.
- Sync with `make sync-shared`, never by hand. `make validate`, `make test-templates` and the template push targets run it first.
- Commit the copies. CI validates each template directory without running `make`.

## Startup Script Flow

The startup script is inline in each template's `template.tf` (e.g. `freeform/template.tf`, the `coder_script.startup` resource). It is not the agent's `startup_script` attribute because `coder_script_order` (`shared/dotfiles.tf`, Coder 2.39+) can only order `coder_script` resources; user dotfiles run after it. DDEV's global settings aren't in the image: the script sets them with `ddev config global` on every start, after `dockerd` is up, because that command needs Docker.

## Sysbox and Docker

Every workspace runs with `runtime = "sysbox-runc"`, which gives it its own Docker daemon. Never use `--privileged` or mount the host's `/var/run/docker.sock`. `docs/content/self-hosting/server-setup.md` covers the host.

## Image version

`image_version` comes from the root `VERSION` file, which the Makefile passes when it pushes a template.
