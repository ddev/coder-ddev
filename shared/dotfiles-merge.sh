#!/usr/bin/env bash
# Runs after `coder dotfiles` on every start (post_clone_script in dotfiles.tf),
# and at the top of the startup script in case that run failed partway.
#
# `coder dotfiles` moves an existing ~/.bashrc to ~/.bashrc.bak and symlinks the
# repository's file in its place. That drops the settings the startup script
# added, and on the next start the startup script would write through the symlink
# into the user's repository. So for the files the startup script writes, put the
# workspace's copy back and load the repository's file at the end of it, where
# the user's settings win.
set -euo pipefail

dotfiles_dir=$(readlink -f "$HOME/.config/coderv2/dotfiles" || true)
[ -n "$dotfiles_dir" ] && [ -d "$dotfiles_dir" ] || exit 0

for name in .bashrc .bash_profile .profile .gitconfig; do
  file="$HOME/$name"
  [ -L "$file" ] || continue
  target=$(readlink -f "$file" || true)
  case "$target" in
    "$dotfiles_dir"/*) ;;
    *) continue ;;
  esac

  rm -f "$file"
  if [ -f "$file.bak" ]; then
    mv "$file.bak" "$file"
  else
    touch "$file"
  fi

  if [ "$name" = .gitconfig ]; then
    if ! git config --global --get-all include.path | grep -qxF "$target"; then
      git config --global --add include.path "$target"
    fi
  else
    line="if [ -r \"$target\" ]; then . \"$target\"; fi"
    if ! grep -qxF "$line" "$file"; then
      printf '\n# Your dotfiles\n%s\n' "$line" >> "$file"
    fi
  fi
  echo "Loading $target from ~/$name"
done
