#!/usr/bin/env bash
# Runs after `coder dotfiles` on every start, even if that failed partway
# (dotfiles.tf), and at the top of the startup script in case it never ran.
#
# `coder dotfiles`, or the repository's install script, replaces ~/.bashrc with a
# symlink to the repository's file. That drops the settings the startup script
# added, and on the next start the startup script would write through the symlink
# into the user's repository. So for the files the startup script writes, put the
# workspace's copy (dotfiles-save.sh) back and load the repository's file at the end of it, where
# the user's settings win.
set -euo pipefail

dotfiles_dir=$(readlink -f "$HOME/.config/coderv2/dotfiles" || true)
[ -n "$dotfiles_dir" ] && [ -d "$dotfiles_dir" ] || exit 0
base_dir="$HOME/.config/coderv2/dotfiles-base"

for name in .bashrc .bash_profile .profile .gitconfig; do
  file="$HOME/$name"
  [ -L "$file" ] || continue
  target=$(readlink -f "$file" || true)
  case "$target" in
    "$dotfiles_dir"/*) ;;
    *) continue ;;
  esac

  rm -f "$file"
  if [ -f "$base_dir/$name" ]; then
    cp -p "$base_dir/$name" "$file"
    # `coder dotfiles` made this one; keep it only if it holds something else.
    if cmp -s "$file" "$file.bak"; then rm -f "$file.bak"; fi
  elif [ -f "$file.bak" ]; then
    mv "$file.bak" "$file"
  else
    touch "$file"
  fi

  if [ "$name" = .gitconfig ]; then
    if ! git config --global --get-all include.path | grep -qxF "$target"; then
      git config --global --add include.path "$target"
    fi
  else
    # The guard stops a loop when the user's .bashrc loads ~/.bash_profile, which
    # loads ~/.bashrc. It is unset afterwards so that a later reload still works.
    guard="_dotfiles_loading_${name#.}"
    line="if [ -z \"\${$guard:-}\" ] && [ -r \"$target\" ]; then $guard=1; . \"$target\"; unset $guard; fi"
    if ! grep -qxF "$line" "$file"; then
      printf '\n# Your dotfiles\n%s\n' "$line" >> "$file"
    fi
  fi
  echo "Loading $target from ~/$name"
done
