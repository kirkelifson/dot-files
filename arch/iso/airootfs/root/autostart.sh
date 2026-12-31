#!/bin/bash
# tty1 only. The VM waits for the driver's final status, not a line of log output.
set -eu
[[ $(tty) == /dev/tty1 ]] || { echo 'Run the installer on tty1.' >&2; exit 1; }
result=/run/arch-kit.result
rm -f "$result"
status=0
python3 -IB /root/installer.py || status=$?
printf '%s\n' "$status" > "$result.tmp"
mv "$result.tmp" "$result"
exit "$status"
