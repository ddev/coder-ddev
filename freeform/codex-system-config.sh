#!/usr/bin/env bash
# Run inside the workspace before the Coder agent starts, including on deselection.
set -euo pipefail

enabled=${1:?Expected true or false}
config_dir=${2:-/etc/codex}
case "$enabled" in
  true|false) ;;
  *) echo "Expected true or false" >&2; exit 1 ;;
esac
config="$config_dir/config.toml"
managed_content='# Managed by DDEV Freeform: Codex permission defaults.
default_permissions = ":danger-full-access"
approval_policy = "never"'

# Do not overwrite another administrator's configuration or follow symlinks.
if [ -L "$config_dir" ] || [ -L "$config" ]; then
  if [ "$enabled" = true ]; then
    echo "Codex full-access system defaults were not applied: configuration is symlinked. Existing settings are preserved; check desktop permissions." >&2
    exit 0
  fi
  echo "Preserving independently managed Codex system configuration symlink."
  exit 0
fi
if [ -e "$config" ] && ! cmp -s "$config" <(printf '%s\n' "$managed_content"); then
  if [ "$enabled" = true ]; then
    echo "Codex full-access system defaults were not applied: configuration is not template-owned. Existing settings are preserved; check desktop permissions." >&2
    exit 0
  fi
  echo "Preserving independently managed Codex system configuration."
  exit 0
fi

if [ "$enabled" = true ]; then
  mkdir -p "$config_dir"
  temporary=$(mktemp "$config_dir/.freeform-config.XXXXXX")
  trap 'rm -f -- "$temporary"' EXIT
  printf '%s\n' "$managed_content" > "$temporary"
  chmod 0644 "$temporary"
  mv -f -- "$temporary" "$config"
  echo "Codex system defaults: full access, no approval prompts. User and client overrides still apply."
else
  rm -f -- "$config"
  echo "Template-managed Codex full-access defaults removed; user and chat settings are unchanged."
fi
