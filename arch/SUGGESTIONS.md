# Arch kit and dot-files suggestions

Stable IDs, not a deployment report. Preserve IDs when moving items into
the register. The original ISO item keeps **#35**; the later SSH template
from the retired root list is **#40** to resolve the collision. See the
[kit guide](README.md) for installation and [tool guide](USAGE.md) for
current behavior.

## Security

1. **Verify firewall enforcement on the target.** [Post-install](post-install.sh)
   includes nftables rules for SSH on 8631, Sunshine and discovery. Confirm
   the actual active rules and effective SSH policy after reboot, including
   the custom-firewall path. Preserve existing policy and test access before
   ending a recovery session. Don't assume every private network is trusted
   or open optional Hermes ports by default.
2. **Pin remaining mutable downloads.** The gaming list is required locally,
   not piped from a raw URL. Production still clones or updates a moving
   checkout; define a reviewed revision for code and lists. Review unpinned
   Grok and Antigravity installers running as the target user and AUR sources
   (see #4). Use reviewed versions and independent digests where available.
3. **Finish Secure Boot.** The kit offers interactive `sbctl` enrollment and
   signing. Verify firmware state, actual boot artifacts and automatic
   re-signing after kernel and bootloader upgrades; add missing hooks if
   needed. Keep a tested recovery path.
4. **Review AUR upgrades.** The [builder](aur-build.sh) clones recipes for
   missing packages and builds as the target user; pacman installs as root.
   Review PKGBUILD changes and dependencies before builds and upgrades;
   consider recording reviewed commits rather than tracking branch tips.

### Encrypted boot

6. **Complete the LUKS recovery and TPM2 plan.** The [disk layout](archinstall/user_configuration.json)
   already requests LUKS for the btrfs root, not the ESP. Verify physical
   keyboard unlock and recovery first. Evaluate optional `systemd-cryptenroll`
   TPM2 unlock, required initramfs changes and an independently stored
   recovery key. A VM-only unlock shortcut is not a hardware test.
7. **Evaluate a signed UKI and measured boot.** Combine kernel, initrd and
   command line, test update/re-signing via the mkinitcpio preset and
   systemd-boot, then assess TPM2 sealing against measured state (PCR 11)
   with a recovery path for changes. Coordinate with #3 and #6.

## Development

8. **Add a `justfile`.** Make lint, ISO preparation/build and explicitly
   local VM stages discoverable without bypassing safety gates.
9. **Evaluate `atuin`.** Decide how opt-in history sync should interact with
   Fish's failed-command removal, private commands and `Ctrl+R`.
10. **Container orchestration.** Evaluate `podman-compose` or Compose against
    the Podman socket; add a real rootless container check rather than
    assuming subordinate UID/GID entries prove the runtime works.

## Gaming

12. **Evaluate `gamescope`.** Test HDR support on the actual display stack,
    per-game scaling and tearing behavior.
13. **Evaluate Heroic Games Launcher** for GOG/Epic alongside Steam and the
    listed `protonup-qt` package.
14. **Benchmark Proton synchronization.** Compare supported NTSYNC settings
    using repeatable CPU-bound workloads and frame times. Consider enabling
    MangoHud per game instead of globally.

## Appearance

17. **Restyle SDDM.** The [theme helper](sway/scripts/update-sddm-background)
    adapts elarun's background and accent. Consider a minimal Qt 6 QML
    greeter matching Waybar, with a clock and no user list.
18. **Pacman cosmetics.** Consider `Color` and `ILoveCandy` in addition to
    the existing parallel-download tuning. Preserve local settings.

## Image generation

21. **ISO checksums and reproducibility.** Emit `SHA256SUMS` beside the ISO,
    consider signing with a dedicated release key and compare independent
    builds. Investigate pinned inputs, `SOURCE_DATE_EPOCH` and normalized
    timestamps; a checksum alone doesn't make a build reproducible.

### Credential lifecycle

35. **Keep credentials off reusable media.** [Profile preparation](build-iso.sh)
    uses the minimal [bootstrap list](iso/packages-bootstrap.txt); the
    [live installer](iso/airootfs/root/installer.py) prompts for the login
    password and LUKS passphrase and uses private temporary files in `/run`.
    Retain regression coverage for the generated profile and finished image,
    including stale build inputs. Previously generated sensitive media and
    workspaces still need an owner decision; don't assume they're sanitized.

## Optional services and backups

23. **Make Hermes installation reproducible without making it mandatory.**
    [Gateway setup](setup-hermes-gateway.sh) and [restore](HERMES-RESTORE.md)
    already bootstrap an absent launcher. Consider one reviewed, pinned
    user-level installation step shared by both. Keep gateway enrollment,
    messaging and LAN TLS opt-in. The separately gated proxy isn't a gateway.

### Off-host backup

27. **Schedule opt-in backups.** `host-backup` and `hermes-backup` are manual
    exports, not automatic off-host copies. Decide which project, Pi, config
    and data directories to include, how to protect credentials, retention
    and restore tests before adding a Borg or rsync timer for a host-local
    NAS destination. Local snapshots aren't an independent backup.

## Repo-wide

36. **Conditional Git identity.** Consider `includeIf` for work trees and
    a local, uncommitted identity file such as `~/.gitconfig-work`.
37. **Intel Mac portability (deferred).** The current policy deliberately
    targets Apple Silicon. Only if support expands, derive the Homebrew
    prefix consistently in `install` and `macos/gui-env.sh`.
38. **Check PATH and environment drift vs `install`.** The Fish
    config ↔ `gui-env.sh` half is done: `gui-env:` / `gui-env-var:` marker
    lines in config.fish are diffed by gui-env.sh on every run. Still open:
    comparing what `install` writes against the same sources without
    erasing platform differences.
39. **Consider Dependabot for GitHub Actions updates.** The workflows now
    pin actions by commit SHA and note each release tag alongside it.
40. **SSH config template.** Consider an optional base include for keepalives,
    connection multiplexing and explicit agent-forwarding policy. Preserve
    local hosts and existing config; don't enable forwarding globally.
41. **Gitea CI offload to xeno.** Register the official `gitea-runner`
    (extra repo) on xeno against the debprox gitea; a shell label for
    `/dev/kvm` jobs (VM tests, ISO builds) and podman-container labels for
    the rest. Guardrails: dedicated runner user (never `xtc`), rootless
    podman, concurrency 1 for VM jobs, own repos only, and runner storage
    on a pruned schedule (host disk is 83% full).
42. **Per-window identity in `bin/arch/sway-window` when one terminal owns
    several windows.** ghostty spawns every window from ONE process, so
    `window_for_tty`/`window_for_pid` (holds_tty / surface-pid matching)
    match every window of that terminal and return the first in tree order —
    a toast click can focus the WRONG window when two ghostty windows exist
    (seen live: `tai . ~/dot-files` and `hermes ~/s/preferredathlete`, both
    pid 3049). The linux-notify plugin works around it with title matching
    (`windows_by_title`); `tmux-agent-state` and `hermes-follow` still use
    `window_for_tty` and can mis-target until this is fixed (e.g. tiebreak
    matching windows by the tty-holding process's cwd against the title).

## Done register (numbers kept for cross-references)

These are changes shipped in the repository, not claims about a live host.

- **#5** btrfs scrub timer.
- **#11** CLI tools: tshark, xh, aria2 and ethtool coverage.
- **#15** systemd-oomd swap policy and memory tools. See [notification
  limitations](USAGE.md#memory-storage-and-backups).
- **#16** `waylust` palette generation and host-local [wallpaper and accent](USAGE.md#wallpaper-and-color).
- **#19** reflector configuration and timer.
- **#20** [ISO smoke workflow](../.github/workflows/iso-smoke.yml) for live
  boot. The [full VM chain](test/README.md) remains local only.
- **#22** PipeWire/WirePlumber user-unit setup; verify sockets and playback
  separately.
- **#24** Xwayland listed in the gaming set.
- **#25** paccache timer.
- **#26** version-digit anchors in the paru and AUR package globs avoid
  sweeping up matching `-debug` packages.
- **#28** firmware check in the weekly [update notifier](USAGE.md#updates).
- **#29** smartmontools and scheduled smartd tests.
- **#30** LACT listed for GPU controls.
- **#31** EasyEffects listed; personal DSP presets remain local.
- **#32** wf-recorder and the region recording toggle.
- **#33** `pkg-drift` report, allowlist, interactive triage and JSON output.
- **#34** Arch news in the weekly check, alongside #28.

**Recorded decisions:** skip distrobox; keep #10 as the Compose proposal.
[YubiKey PAM](../YUBIKEY.md) is guided and optional, with host-local
registration. Firmware updates stay manual. Keep oomd swap-based; broader
memory-pressure killing was declined.

**Earlier host checks, not guarantees:** previous observations covered
async discard, Snapper/snap-pac, persistent journals, GPU drivers, rootless
Podman IDs, SSH policy, Wi-Fi dependencies, fonts, zram, RTC, microcode and
absence of `paru-debug`. Recheck on a new target rather than treating those
observations as installer tests.
