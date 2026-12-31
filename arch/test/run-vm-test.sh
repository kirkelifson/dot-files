#!/bin/bash
# One disposable disk, one host process supervising both boots. Never in CI.
set -euo pipefail
[[ -n ${CI:-} ]] && { echo 'VM tests must never run in CI.' >&2; exit 1; }
cd "$(dirname "${BASH_SOURCE[0]}")"
umask 077
exec python3 -Bu vm.py "$@"
