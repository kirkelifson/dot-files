# Arch guest validation

Do not use a wrapper or VM harness that asks for `user_credentials.json`.
It predates the console installer. Never transfer a real LUKS passphrase
to a builder or use a key on the ESP to stand in for a keyboard unlock.

## CI and offline tests

`python3 -B -m unittest discover -s . -p 'test_arch_*.py'` runs offline
fixtures only. `python3 arch/test/check-configs.py` validates the tracked
layout. CI also prepares a profile with a throwaway public key. `iso-smoke`
builds the real ISO and polls `/dev/vcs1` over SSH for the hostname prompt,
without attaching a target. QEMU tries KVM first, then TCG. Only failures
upload diagnostics. **Never run the full harness in CI.**

On an Arch desktop, run `python3 arch/test/test_sway_pin.py` (isolated
headless Sway/foot), `python3 arch/test/test_hermes_follow.py` (toast
attribution), `python3 arch/test/test_waybar_media.py` (private mpv socket),
and `arch/test/test-local-drives.sh` (synthetic data disks). These are local only.diff --git a/arch/SUGGESTIONS.md b/arch/SUGGESTIONS.md
