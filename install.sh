#!/usr/bin/env bash
set -eux

OS="$(uname)"

if ! command -v stow >/dev/null 2>&1; then
  if [[ "$OS" == "Darwin" ]]; then
    brew install stow
  else
    sudo pacman -Sy stow
  fi
fi

for dir in stow-*/
do
  ln -sf ../.stow-local-ignore $dir/
  stow -v --target=$HOME $dir
  test -f "$(basename $dir)_after".sh && bash "$(basename $dir)_after".sh
done

# Custom pacman repos (no-op off Arch); the stowed pre-refresh-pacman hook re-runs it.
./pacman/setup.sh
exit 0
