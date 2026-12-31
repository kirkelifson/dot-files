#!/usr/bin/env bash
# Run only in a disposable CI home, never against a developer's dotfiles.
set -euo pipefail
[[ -n ${CI:-} ]] || { echo 'Requires a disposable CI home' >&2; exit 1; }

# The lint job already runs the unit suite on Linux. Keep BSD and Bash 3.2 coverage.
if [[ $(uname -s) != Linux ]]; then python3 tests/test_install.py; fi
snapshots=$(mktemp -d)
trap 'rm -rf "$snapshots"' EXIT
for pass in first second; do
  bash ./install
  python3 tests/test_install.py --link-snapshot > "$snapshots/$pass"
done
diff -u "$snapshots/first" "$snapshots/second"

vim -Nu "$HOME/.vimrc" -es -c quit
tmux -f "$HOME/.tmux.conf" -L citest start-server \; kill-server
git config -f "$HOME/.gitconfig" -l >/dev/null
fish -c true
