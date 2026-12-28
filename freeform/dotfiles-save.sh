# When the startup script exits, keep a copy of each shell and Git file it
# writes. dotfiles-merge.sh restores these after a dotfiles repository replaces
# the originals; an install script that uses `ln -sf` leaves no other copy.
# A trap, so that a startup script that stops early saves them too.
_save_dotfiles_base() {
  local dir="$HOME/.config/coderv2/dotfiles-base" name
  mkdir -p "$dir" && chmod 700 "$dir" || return 0
  for name in .bashrc .bash_profile .profile .gitconfig; do
    # A symlink here is the user's own file, not the workspace's.
    if [ -f "$HOME/$name" ] && [ ! -L "$HOME/$name" ]; then
      cp -p "$HOME/$name" "$dir/$name" || true
    fi
  done
}
trap _save_dotfiles_base EXIT
