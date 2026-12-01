#!/usr/bin/env bash
# Builds the ALSA card-profile (ACP) mixer paths dir WirePlumber loads via
# ACP_PATHS_DIR; run by wireplumber.service.d/acp-paths-override.conf.
#
# Why: on laptops with a combo (TRRS) jack, e.g. the Framework 13 Pro's ALC285,
# any plug (even a mic-only lapel mic) trips "Headphone Jack". The stock speaker
# path then marks Speakers "not available", and WirePlumber refuses to link any
# stream to an unavailable route, so speakers can't be used with the mic in.
#
# Fix: every stock path is symlinked (so package updates still apply), except
# analog-output-speaker.conf, which is patched to:
#   - stay available ("unknown") while the headphone jack is plugged, and
#   - rank just below headphones (98 < 99), so plugging in still auto-switches.
# If the stock file no longer matches, it falls back to the stock dir unchanged.
#
# These dotfiles are shared, so the patch only applies on the machines listed
# in PATCHED_MODELS (DMI "sys_vendor|product_name"). Everywhere else the dir is
# just a link to the stock paths, i.e. stock behaviour.
set -u

PATCHED_MODELS=(
  "Framework|Laptop 13 Pro (Intel Core Ultra Series 3)"
)

src="${ACP_STOCK_PATHS:-/usr/share/alsa-card-profile/mixer/paths}"
dmi="${ACP_DMI_DIR:-/sys/class/dmi/id}"
dest="${1:?usage: $0 <dest-dir>}"
name=analog-output-speaker.conf

fallback() {
  echo "acp-paths-override: $*; using stock paths" >&2
  mkdir -p "$(dirname "$dest")" && rm -rf "$dest" && ln -sfn "$src" "$dest"
  exit 0
}

model="$(cat "$dmi/sys_vendor" 2>/dev/null)|$(cat "$dmi/product_name" 2>/dev/null)"
patched=no
for m in "${PATCHED_MODELS[@]}"; do [ "$model" = "$m" ] && patched=yes; done
[ "$patched" = yes ] || fallback "not enabled for '$model'"

[ -f "$src/$name" ] || fallback "$src/$name missing"
mkdir -p "$(dirname "$dest")" || fallback "cannot create $(dirname "$dest")"
tmp="$(mktemp -d "$dest.XXXXXX")" || fallback "mktemp failed"
trap 'rm -rf "$tmp"' EXIT

ln -s "$src"/* "$tmp"/ || fallback "linking stock paths failed"
rm "$tmp/$name"
sed -e '/^\[Jack Headphone\]$/,/^\[/ s/^state\.plugged = no$/state.plugged = unknown/' \
    -e 's/^priority = 100$/priority = 98/' \
    "$src/$name" >"$tmp/$name" || fallback "patching $name failed"

grep -qx 'priority = 98' "$tmp/$name" || fallback "priority line not found in $name"
sed -n '/^\[Jack Headphone\]$/,/^\[/p' "$tmp/$name" | grep -qx 'state.plugged = unknown' ||
  fallback "[Jack Headphone] state.plugged line not found in $name"

rm -rf "$dest" && mv "$tmp" "$dest" || fallback "installing $dest failed"
trap - EXIT
