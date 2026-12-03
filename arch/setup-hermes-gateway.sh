#!/usr/bin/env bash
# Opt-in, as the Arch user's SSH login; never as root or from post-install.
set -euo pipefail

usage() {
  printf 'Usage: bash arch/setup-hermes-gateway.sh [--adopt-running]\n'
  printf '  --adopt-running  Hand an existing manual gateway over to systemd.\n'
}

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

adopt=false
case "${1:-}" in
  '') ;;
  --adopt-running) adopt=true; shift ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac
(( $# == 0 )) || { usage >&2; exit 2; }

[[ $(uname -s) == Linux && -r /etc/arch-release ]] || die 'run on the installed Arch host'
(( EUID != 0 )) || die 'run as the gateway user, without sudo'
[[ -z ${HERMES_HOME:-} || $HERMES_HOME == "$HOME/.hermes" ]] || die 'this script manages only the standard Hermes home'
user=$(id -un)
[[ $(loginctl show-user "$user" -p Linger --value) == yes ]] ||
  die "enable the user manager at boot first: sudo loginctl enable-linger $user"
systemctl --user list-units --no-pager >/dev/null

export PATH="$HOME/.local/bin:$PATH"
if ! command -v hermes >/dev/null; then
  curl --proto '=https' -fsSL https://hermes-agent.nousresearch.com/install.sh |
    bash -s -- --non-interactive --skip-browser --skip-computer-use
  hash -r
fi
command -v hermes >/dev/null || die 'Hermes launcher not found after install'

# Leave a healthy service alone on repeat runs; never interrupt a manual
# gateway unless the caller explicitly requests a drain-aware handover.
unit=hermes-gateway.service
if systemctl --user is-active --quiet "$unit"; then
  systemctl --user enable "$unit"
else
  if [[ $adopt == false ]]; then
    # Attach can fail while a gateway is starting or draining. Only the
    # explicit absent verdict means it is safe to install and start the unit.
    if receipt=$(hermes --profile default gateway attach --json 2>/dev/null); then
      die 'a gateway is already running outside the user service; rerun with --adopt-running to hand it over'
    else
      probe_status=$?
    fi
    state=$(python3 -c 'import json, sys; print(json.load(sys.stdin)["state"])' <<<"$receipt" 2>/dev/null) ||
      die 'could not determine gateway state; check hermes gateway status'
    unset receipt
    [[ $probe_status == 5 && $state == absent ]] ||
      die "gateway is not confirmed absent (state: $state); check hermes gateway status before proceeding"
  fi
  hermes --profile default gateway install --no-start-now --start-on-login
  if [[ $adopt == true ]]; then
    hermes --profile default gateway restart
  else
    hermes --profile default gateway start
  fi
fi

systemctl --user is-enabled "$unit"
systemctl --user is-active "$unit"
for ((attempt = 1; attempt <= 15; attempt++)); do
  # Attach is read-only apart from minting an ephemeral ticket. Do not print it.
  if hermes --profile default gateway attach --json >/dev/null 2>&1; then
    printf 'Hermes gateway is ready for SSH clients.\n'
    break
  fi
  (( attempt < 15 )) || die 'gateway did not become ready; check journalctl --user -u hermes-gateway'
  sleep 1
done
printf '\nFor a fresh install, run: hermes model\n'
printf 'Optional messaging setup: hermes gateway setup (not needed for SSH clients).\n'
