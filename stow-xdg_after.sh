#!/usr/bin/env bash
# Runs from install.sh after stow-xdg is stowed.
# Unfolds stowed systemd drop-in dirs, and ensures Omarchy's hyprland.lua
# loads the stowed hypr/personal.lua.
set -euo pipefail

# systemd ignores a drop-in dir that is itself a symlink, which is what stow
# makes when the dir doesn't exist yet. Unfold it: real dir, linked files.
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
for dropin in "$config_home"/systemd/user/*.service.d; do
  [ -L "$dropin" ] || continue
  source_dir="$(cd "$dropin" && pwd -P)"
  rm "$dropin"
  mkdir "$dropin"
  for file in "$source_dir"/*.conf; do
    ln -s "$(realpath --relative-to="$dropin" "$file")" "$dropin/"
  done
  echo "Unfolded $dropin so systemd loads it"
done
command -v systemctl >/dev/null 2>&1 && systemctl --user daemon-reload 2>/dev/null || true

hyprland_lua="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprland.lua"
require_line='require("hypr.personal")'

# Not an Omarchy/Hyprland Lua machine (e.g. macOS): nothing to do.
[ -f "$hyprland_lua" ] || exit 0

grep -qxF "$require_line" "$hyprland_lua" && exit 0

if grep -qxF 'require("hypr.autostart")' "$hyprland_lua"; then
  sed -i.bak "/^require(\"hypr.autostart\")\$/a $require_line" "$hyprland_lua"
  rm -f "$hyprland_lua.bak"
else
  printf '\n%s\n' "$require_line" >>"$hyprland_lua"
fi

echo "Added $require_line to $hyprland_lua"
