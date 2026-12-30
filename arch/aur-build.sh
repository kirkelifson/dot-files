#!/bin/bash
# aur-build.sh — AUR build helper, SOURCED by arch/post-install.sh (never
# executed directly: running it only defines build_aur and exits).
# Globals provided by the caller: TARGET_USER (who runs makepkg/git/gpg),
# BUILD (chowned scratch dir), and the warn() logger from post-install.sh.

# Recursively build+install one AUR package and its AUR dependencies.
# Repo deps install individually as root, AUR deps recurse (makepkg itself
# never needs sudo); one unresolvable dep must not abort the others.
# shellcheck disable=SC2154  # TARGET_USER/BUILD/warn come from the sourcing script
build_aur() {
  local pkg="$1" depth="${2:-0}" srcinfo dep key
  if (( depth > 4 )); then
    warn "$pkg: dependency nesting deeper than 5 levels — build manually"
    return 1
  fi
  if pacman -Q "$pkg" >/dev/null 2>&1; then
    (( depth == 0 )) && echo "  AUR: $pkg (already installed)"
    return 0
  fi
  echo "  AUR: $pkg"
  sudo -u "$TARGET_USER" git clone -q --depth 1 "https://aur.archlinux.org/$pkg.git" "$BUILD/$pkg" \
    || { warn "$pkg: clone from AUR failed"; return 1; }
  srcinfo=$(sudo -u "$TARGET_USER" bash -c "cd '$BUILD/$pkg' && makepkg --printsrcinfo")
  # Import PGP keys the sources are signed with, else makepkg aborts
  # on signature verification (e.g. 1Password's release key). Try
  # ubuntu's keyserver FIRST: keys.openpgp.org strips UIDs from
  # unverified keys and gpg then SILENTLY SKIPS the import (exit 0,
  # nothing in the keyring). Verify the key actually landed.
  while IFS= read -r key; do
    imported=""
    for ks in keyserver.ubuntu.com keys.openpgp.org; do
      if sudo -u "$TARGET_USER" gpg --batch --keyserver "$ks" --recv-keys "$key" \
         && sudo -u "$TARGET_USER" gpg --batch --list-keys "$key" >/dev/null 2>&1; then
        imported=1
        break
      fi
    done
    [[ -n $imported ]] \
      || warn "$pkg: could not import signing key $key — signature check may fail"
  done < <(awk '/validpgpkeys =/ {print $3}' <<<"$srcinfo")
  # One unresolvable dep must not abort the others: repo deps install
  # individually as root, AUR deps recurse (they're not in pacman repos).
  # Field-match $1 exactly so optdepends (optional, trailing ": desc")
  # are excluded — SRCINFO lines are tab-indented, so no ^ anchor.
  for dep in $(awk '$1 ~ /^(make|check)?depends(_[a-z0-9]+)?$/ && $2 == "=" {print $3}' <<<"$srcinfo" | sort -u); do
    if pacman -Si "$dep" >/dev/null 2>&1; then
      pacman -S --needed --noconfirm "$dep" >/dev/null \
        || warn "$pkg: repo dep $dep failed to install — makepkg will likely fail"
    else
      build_aur "$dep" $((depth + 1)) || warn "$pkg: AUR dep $dep failed"
    fi
  done
  if sudo -u "$TARGET_USER" bash -c "cd '$BUILD/$pkg' && makepkg -f --noconfirm" \
     && pacman -U --noconfirm "$BUILD/$pkg/$pkg-"[0-9]*.pkg.tar.zst; then
    echo "  $pkg installed"
  else
    warn "$pkg: makepkg or pacman -U failed — check output above"
    return 1
  fi
}
