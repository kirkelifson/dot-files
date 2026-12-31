# Arch guest validation

Do not use a wrapper or VM harness that asks for `user_credentials.json`.
It predates the console installer. Never transfer a real LUKS passphrase
to a builder or use a key on the ESP to stand in for a keyboard unlock.

Prefer a native x86_64 Arch builder. From the repo root:

```sh
ARCH_BUILDER=arch-builder bin/arch/remote-vm-test
```

Use the builder's SSH alias. `REMOTE_VM_HOST` overrides `ARCH_BUILDER`;
`REMOTE_VM_DIR` is a single directory name under the remote home (default
`dot-files-kvm`). `VM_STAGE=smoke bin/arch/remote-vm-test` stops after the
live-boot assert instead of the full install chain. Check `/dev/kvm` is
readable and writable, the work disk
has space for a sparse 64 GiB guest plus the ISO build, and the builder has
`archiso`, QEMU x86 and qemu-img, `edk2-ovmf`, Python 3, OpenSSH, Tesseract
and English language data. Each launch gets fresh loopback-only SSH ports.
`VM_SMP=8 VM_MEM=8192` are the remote defaults, reused for both launches.
The wrapper refuses to silently switch to emulation.

Three stages run locally from the repo root: `preflight` checks tools
without booting, `smoke` boots the built ISO and asserts it over SSH
(never installs — minutes on KVM), and `all` runs the full chain below.

Review your working changes before running: tracked files including local
edits are sent, not `.git`, caches, local credentials or VM state.
`arch/snapshot.py` whitelists `installer.py` and `10-live-keys.conf` so
those two also work before their first commit; every other NEW source
input must be added to the index first. The VM runs post-install
against that snapshot, not a GitHub clone. The SSH user prepares a new
private run directory. From its `arch/iso`, the only elevated host step is
`sudo mkarchiso -v -r -w ../../work -o ../test/vm/iso .` (interactive).
With RAM to spare, point the work directory at tmpfs (e.g. `-w /tmp/archiso-work`);
the squashfs pass re-reads it repeatedly, and the container build in
`build-iso.sh` already does this via `--tmpfs /work`.
The profile executes as root, so use a trusted checkout. Never grant standing
sudo. No physical drive is attached. Save console output if you need a log:
remote state is disposable. On interrupted builds, check the reported run
path for mounts and running guests before any cleanup; never remove the parent.

## What counts as a pass

1. The live guest reaches each tty1 prompt; a synthetic user and random
   login/LUKS passwords go through the real keyboard path. The installer
   exits successfully and checks the encrypted root, ESP and initramfs.
2. While those mounts are still open, guest prep installs the run's public
   key and enables SSH. The live guest powers off cleanly. No ESP unlock
   key, guest passwordless sudo, writable host share or reset shortcut.
3. The disk boots with the same OVMF variables. OCR locates the initramfs
   prompt, QMP types the passphrase, and SSH verifies the installed host key.
   The service exit and fresh post-install summary must both show success.
4. The guest reboots via hardened SSH (guest port 8631), unlocks
   again and returns a different boot ID. `verify-install.sh --vm` runs as
   the desktop user and its exit code matters. Firmware, mounts, packages,
   unit enablement, firewall and SSH still matter without a GPU or desktop.

This is not a physical boot or graphical login. Test AMD acceleration, actual
sound, display, streaming, Secure Boot and Windows boot separately. For
production media see [the install guide](../README.md#10-preconfigured-arch-image).

## Mac fallback

`brew install qemu tesseract` and start Docker. `arch/test/run-vm-test.sh preflight`
checks local tools/firmware without booting. Apple Silicon uses x86_64 TCG;
prefer the builder. If the matching blank OVMF vars file is missing, set
`VM_OVMF_VARS` to a compatible **unused template**, not another guest's NVRAM.
Homebrew QEMU 11.2 can lack `edk2-i386-vars.fd`. With its 3,653,632-byte
x86_64 code, use the [upstream blank template](https://raw.githubusercontent.com/qemu/qemu/v11.0.0/pc-bios/edk2-i386-vars.fd.bz2)
after decompression (540,672 bytes; SHA-256
`5d2ac383371b408398accee7ec27c8c09ea5b74a0de0ceea6513388b15be5d1e`).
Run `./arch/build-iso.sh --vm` then `arch/test/run-vm-test.sh all` (or
`smoke` first — on TCG the boot alone is slow, so the fast assert still
beats waiting on a full install). The
private `arch/test/vm/` is single-use; preserve or remove it yourself after
shutdown. Do not flash a VM image. Never reuse legacy password-bearing ISOs.

## CI and offline tests

`python3 -B -m unittest discover -s tests` from the repo root runs the offline
suites, including the arch contract tests. `python3 arch/test/check-configs.py`
validates the tracked
layout. CI also prepares a profile with a throwaway public key. `iso-smoke`
builds the real ISO and polls `/dev/vcs1` over SSH for the hostname prompt,
without attaching a target. QEMU tries KVM first, then TCG. Only failures
upload diagnostics. **Never run the full harness in CI.**

On an Arch desktop, run `python3 arch/test/test_sway_pin.py` (isolated
headless Sway/foot), `python3 arch/test/test_hermes_follow.py` (toast
attribution), `python3 arch/test/test_waybar_media.py` (private mpv socket),
and `arch/test/test-local-drives.sh` (synthetic data disks). These are local only.
