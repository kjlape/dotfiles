#!/usr/bin/env bash
# Install custom pacman repositories, idempotently. Runs from install.sh and from
# the Omarchy hook stow-xdg/.config/omarchy/hooks/pre-refresh-pacman.d/custom-repos,
# which fires after `omarchy channel set` / `omarchy refresh pacman` rewrite
# /etc/pacman.conf from the channel template.
#
# 1. Trusts every key in keys/<FINGERPRINT>.gpg (the file must hold that key).
# 2. Installs custom-repos.conf as /etc/pacman.d/custom-repos.conf.
# 3. Appends an Include for it to the end of /etc/pacman.conf (lowest priority).
#
# Uses sudo for anything that touches the keyring, including the read-only check
# below: its trustdb is root-owned, so an unprivileged gpg fails there.
set -euo pipefail

command -v pacman-key >/dev/null 2>&1 || exit 0 # not Arch: nothing to do

here="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
conf=/etc/pacman.conf
snippet=/etc/pacman.d/custom-repos.conf
marker="Include = $snippet"
keyring=/etc/pacman.d/gnupg

for key in "$here"/keys/*.gpg; do
  [[ -e $key ]] || continue
  fpr="$(basename "$key" .gpg)"

  # The file's name pins the fingerprint; refuse a file holding anything else.
  actual="$(gpg --show-keys --with-colons "$key" 2>/dev/null | awk -F: '$1 == "pub" { getline; print $10 }')"
  if [[ $actual != "$fpr" ]]; then
    echo "pacman/setup.sh: $key holds key '$actual', not $fpr; skipping" >&2
    continue
  fi

  # Already in pacman's keyring with full validity (locally signed): skip.
  # Needs sudo: as a normal user gpg cannot write the root-owned trustdb and
  # exits 2, which `set -e` would turn into an abort. Any failure means "not
  # trusted yet", so tolerate it and let the empty validity fall through.
  validity="$(
    { sudo gpg --homedir "$keyring" --with-colons --list-keys "$fpr" 2>/dev/null || true; } |
      awk -F: '$1 == "pub" { print $2; exit }'
  )"
  [[ $validity == f || $validity == u ]] && continue

  sudo pacman-key --add "$key"
  sudo pacman-key --lsign-key "$fpr"
done

if ! cmp -s "$here/custom-repos.conf" "$snippet"; then
  sudo install -m 644 -o root -g root "$here/custom-repos.conf" "$snippet"
  echo "Installed $snippet"
fi

if ! grep -qxF "$marker" "$conf"; then
  printf '\n%s\n' "$marker" | sudo tee -a "$conf" >/dev/null
  echo "Added '$marker' to the end of $conf"
fi
