# Arch Install — Suggestions

Ideas for the arch kit (`arch/`) and the installed desktop, grounded in the
current state of the kit and the machine. Item numbers are permanent — kit
comments and commit messages reference them — so completed items collapse
into the register at the bottom instead of being renumbered.

## Security

1. **Add a firewall — the biggest gap.** post-install hardens sshd
   (pubkey-only, port 8631, AllowUsers) but nothing filters traffic: every
   LAN host can reach SSH and any future service (the Hermes webapp binds
   loopback only since the gateway migration, so it is not LAN-exposed).
   Add an nftables base chain in post-install: default
   drop, allow established/loopback + the LAN subnet (10.0.0.0/24).
   If the webapp ever goes LAN-wide (`webapp.host: 0.0.0.0`), note plain
   HTTP there disables browser secure-context features; loopback + SSH
   tunnel stays the safer default.
   Verified on the machine: nftables and iptables are already installed
   (deps of podman and iproute2, not new kit packages), nftables.service
   is disabled, and /etc/nftables.conf is the untouched Arch example — it
   allows only port 22, so switching it on as-is would lock out the real
   8631 listener. The kit should rewrite that conf and enable the unit.

2. **Pin every unversioned fetch in post-install.** Unversioned URLs run
   unreviewed future content into a root context on every fresh install;
   pin each to a commit SHA or tag + checksum (Sunshine — now pinned in
   post-install.sh with tag + SHA256 — is the worked example):
   - `arch/post-install.sh:8` pulls `packages/pacman-gaming.txt` from
     raw.githubusercontent.com/**master** and pipes it to pacman **as
     root** — the worst of the three (pin to a full commit SHA).
   - `arch/post-install.sh:7,84` clones dot-files from **master** and
     then runs the post-install script out of that checkout — pin to a
     commit SHA the way the ISO pins its own files.
   - The AUR recipe clones PKGBUILDs at git master — same class of
     exposure; overlapping with item 4's review pass, but pinning commits
     in `packages/aur.txt` closes it fully.

3. **Finish Secure Boot.** post-install's sbctl step is interactive and
   hasn't been run on this machine (sbctl isn't installed). Beyond enrolling
   keys: add the sbctl pacman hook so kernel/systemd-boot updates re-sign
   automatically, otherwise the next kernel update bricks the boot.

4. **AUR upgrade review pass.** The post-install paru recipe builds AUR
   packages from git master. Suggest eyeballing PKGBUILD diffs before
   re-running post-install on the installed machine, or pinning commits in
   `packages/aur.txt` for the small set it installs. (1password already
   verifies its PGP signature — good.)

6. **Full-disk encryption (LUKS2 + systemd-cryptenroll TPM2).** README §12
   defers encryption to a reinstall because converting btrfs root to LUKS
   afterwards is effectively a rebuild. Add the LUKS layout to the
   archinstall config (`encryption_password`), the `systemd` + `sd-encrypt`
   hooks to mkinitcpio, and point fstab at the mapped device. Unlock via
   systemd-cryptenroll: enroll the TPM2 so the box boots without a
   passphrase under normal conditions, plus an enrolled recovery key so
   TPM failure (firmware update, hardware change) has a fallback. The ESP
   stays unencrypted (required for boot; nothing sensitive lives there).
   Kit files: `archinstall/user_configuration.json` (disk layout + LUKS),
   `post-install.sh` (mkinitcpio hook update), fstab.

7. **Unified kernel image (UKI) + measured boot.** Pairs with LUKS + Secure
   Boot: a single signed UKI (kernel + initrd + cmdline as one EFI binary)
   closes the initrd tampering gap, eliminates the per-file re-sign hook
   maintenance, and enables measured boot (TPM2 PCR 11) so the LUKS key
   only unseals when the boot chain is intact. systemd-boot supports UKI
   natively under `/boot/EFI/Linux`. Kit files: `/etc/mkinitcpio.d/linux.preset`
   (`uki=` line), `post-install.sh` (sbctl sign one EFI instead of three
   files), archinstall config (no separate initrd line needed).

## Development

8. **`just` as the repo task runner.** The ISO build, VM-test invocations,
   and lint commands are long one-liners living in README prose.
   A `justfile` at the repo root makes them runnable and discoverable.

9. **`atuin`.** Synced, full-text-searchable shell history (Ctrl-R that
    actually works). One conflict to resolve first: `fish_postexec`
    deletes failed commands from history — decide whether atuin's history
    is filtered the same way.

10. **Container orchestration.** podman is installed but nothing
    composes: add `podman-compose` (or docker-compose against the podman
    socket). Rootless podman looks configured (subuid present) — worth a
    verify-install check that it actually works (`podman run hello-world`).

## Gaming

12. **`gamescope`.** Not installed, and sway/wlroots has no HDR —
    `gamescope --hdr-enabled` is the only HDR path (arch/README.md notes this).
    It also solves per-game fractional scaling and tearing quirks.

13. **`heroic-games-launcher` (AUR)** — GOG/Epic front-end next to Steam;
    pairs with protonup-qt (already installed) for ProtonGE management.

14. **Proton experiments**: with a 7900 XT, try `PROTON_USE_NTSYNC=1` on
    modern Proton builds (kernel supports ntsync) for throughput in
    CPU-bound titles; measure with `hyperfine`-style before/after frametime
    via the MangoHud overlay. MangoHud is installed but opt-in — consider
    `MANGOHUD=1` in a game-launch wrapper instead of globally.

## Look & feel (joy)

17. **Restyle the sddm theme.** The login screen is a cloned elarun with a
    swapped background — functional but dated. A minimal custom QML
    matching the waybar palette (dark panel, no user list, clock) would
    make the login feel like the rest of the setup.

18. **pacman.conf cosmetics.** Still at defaults: add `Color` and
    `ILoveCandy` (the pacman progress bar becomes Pac-Man — free joy).
    post-install can write these idempotently.

## Install kit / image generation

35. **Keep credentials out of the ISO.** `build-iso.sh` currently copies
    `user_credentials.json` into the source profile and the finished image.
    Prompt at boot and pass archinstall a private temporary credentials file,
    or use archinstall's encrypted credentials file with a separately supplied
    decryption key. Keep real passwords off reusable boot media.

21. **ISO checksums + reproducible builds.** `build-iso.sh` should emit
    `SHA256SUMS` next to the ISO (and optionally a signed digest once
    sbctl keys exist). Setting `SOURCE_DATE_EPOCH` / normalizing mtimes
    gets close to reproducible ISOs, so two builds of the same commit are
    byte-comparable — a strong tamper check for a security-sensitive image.

## Machine-state gaps — working here, not automated

23. **Hermes Agent is still half-invisible to the kit.** Current state: the
    gateway is installed by
    arch/setup-hermes-gateway.sh (`hermes gateway install` writes and owns
    hermes-gateway.service — no ports or paths baked in; the web UI is the
    gateway webapp, configured by webapp.port/webapp.host in
    ~/.hermes/config.yaml), the TLS bridge units ship in
    arch/systemd/user/hermes-tls*, hermes-proxy.service ships as a kit unit
    (post-install-gated on the launcher + free port), and the old standalone
    hermes-dashboard.service is retired (disabled in place by the gateway
    migration). Still hand-written and unshipped: the vendor-installer step
    (install.sh run as $TARGET_USER with -H, gated on the hermes launcher
    path). Secrets live in ~/.hermes, none in units.

27. **Nothing backs anything up.** The NAS exposes a backup share
    (the NAS backup share, automounted via local-drives) and there is no
    rsync/restic/borg, no timer, no script anywhere — snapper covers bit
    rot and bad updates; it is not a copy of the data. Opt-in kit
    candidate (tool in the kit like local-drives, machine config local):
    (Partial 2026-12-19: `bin/arch/host-backup` + `bin/arch/hermes-backup`
    export the private state + Hermes home to a gzip the user must store
    off-machine — they do not schedule anything.)
    a small borg (or plain rsync) timer pushing ~/dot-files, ~/.pi,
    ~/.config and chosen data dirs to the share. Decide the scope before
    automating so it doesn't grow into a whole-system sync project.

## Repo-wide (merged from the retired root SUGGESTIONS.md, 2026-12-30)

35. **SSH config template** — add a base `~/.ssh/config` to the repo with
    common settings: keepalive intervals, connection multiplexing
    (`ControlMaster`), agent forwarding defaults; install links or merges it.
36. **`gitconfig` lacks `includeIf` for machine-specific identity** —
    `.gitconfig` hardcodes the personal email. Add an
    `[includeIf "gitdir:~/work/"]` block pointing at an uncommitted
    `~/.gitconfig-work` with a different `user.email`; install could template it.
37. **`gui-env.sh` hardcodes `/opt/homebrew`** — breaks on Intel Macs; derive
    the prefix (`brew --prefix` with a fallback) instead.
38. **PATH/env triplicated** across fish config, gui-env.sh, and `install`,
    kept in sync by hand — add a drift self-check (e.g. gui-env.sh warns when
    its list disagrees with a marker in `config.fish`).
39. **Pin GitHub Actions to commit SHAs** — actions are pinned by major tag
    (`actions/checkout@v5`); tags are mutable. Pin to full SHAs
    (Dependabot can keep them updated). Version pins landed 2026-12-30
    (gitleaks v3, checkout v5, actionlint release + checksums).

## Done register (numbers kept for cross-references)

All shipped 2026-12-09 unless noted:

- **#20** (2026-12-13) CI smoke-boot for the ISO —
  `.github/workflows/iso-smoke.yml`: builds the ISO in docker (same
  `build-iso.sh` path, throwaway keypair + dummy credentials for the
  gitignored preflight files), boots headless in QEMU/TCG and asserts over
  SSH that the live env is up and `autostart.sh` is running. Triggered only
  by `arch/iso/**` / `build-iso.sh` pushes or manual dispatch. The assert
  is OCR-free: two failed runs proved tesseract output differs per engine
  build (Arch merges 'rm'->'n', Ubuntu's fast model renders 'new'->'neu');
  build-iso.sh now bakes the user pubkey into the live env for SSH rescue
  + this assert. First green run: 49117519695 (2026-12-13).

- **#16** (2026-12-10) waylust — `set-wallpaper` runs wallust (`arch/wallust/`
  config, template dumps the palette as JSON) and repaints the sway
  `client.focused` accent (persisted via the `set $accent` line), the waybar
  accents (generated stylesheet imported at the bottom of style.css;
  `reload_style_on_change` picks the rewrite up live), the foot 16-color
  palette (foot.ini include target — new windows only, the pre-forked foot
  server bakes its config at start) and the swaylock indicator colors
  (managed block in ~/.config/swaylock/config); update-sddm-background
  accents the greeter's hostname/clock text. `wallust` is in
  packages/aur.txt.

- **#5** btrfs scrub timer — post-install enables it (live machine already had it).
- **#11** small sharp tools — tshark/xh/aria2 were already listed; ethtool backfilled.
- **#15** systemd-oomd — enabled with a user@.service `ManagedOOMSwap=kill`
  drop-in; plus mem-watch/mem-purge (below) as the warn-and-purge layer.
- **#19** reflector — package listed; post-install writes
  /etc/xdg/reflector/reflector.conf locked to US + EU mirrors and enables
  reflector.timer.
- **#22** PipeWire user units — post-install enables the five units
  (`sudo -u $TARGET_USER env XDG_RUNTIME_DIR=…` pattern next to sunshine);
  fresh installs get sound.
- **#24** xorg-xwayland — added to packages/pacman-gaming.txt.
- **#25** paccache.timer — post-install enables it (live machine already had it).
- **#26** AUR `-debug` glob sweep — both `pacman -U` globs anchored to the
  base package name (`paru-[0-9]*`, `"$pkg/"$pkg-*`).
- **#28** fwupd in the weekly check — check-updates gathers three signals
  independently: pacman/AUR updates, device firmware (`fwupdmgr refresh` +
  `get-updates --json`), Arch news (RSS, state file in ~/.cache; `--dry-run`
  prints). Baseline verified: all 8 updatable devices at current firmware.
- **#29** smartmontools + smartd — package listed; post-install writes a
  managed /etc/smartd.conf (DEVICESCAN, short daily 02:00, long Mondays
  06:00, journal logging) and enables smartd.service.
- **#30** LACT — extra/ (not AUR); listed next to corectrl (CPU side) for
  7900 XT fan curves/VRAM/power on Wayland.
- **#31** easyeffects — package listed; DSP presets stay a hand setup
  (kit ships the tool, not personal presets).
- **#32** wf-recorder + rec-region — package listed; rec-region script in
  arch/sway/scripts with a `$mod+Ctrl+s` toggle binding (same key stops and
  finalizes); check-configs asserts the binding.
- **#33** pkg-drift — bin/arch/pkg-drift (+ allowlist) diffs `pacman -Qqe`
  against the union of packages/*.txt; interactive triage (backfill /
  allowlist / queue a printed `sudo pacman -Rns`), `--json` for agents,
  orphans reported. Baseline seeded from the 42-package drift found here:
  reflector/ethtool/xorg-xwayland/wev backfilled; archinstall base set,
  post-install GPU provider set, and chatgpt-bin's promoted deps allowlisted.
- **#34** Arch news before a blind -Syu — part of #28.
- **mem-watch/mem-purge** (follow-up to #15) — swap ≥ 60% fires one mako
  warning with the top 3 consumers; click opens mem-purge (fzf multi-select
  killer, session-critical processes protected). oomd stays the backstop.

**Decisions recorded (do not re-propose):** distrobox — considered and
skipped (podman-compose, #10, stays the container story). YubiKey
pam_u2f — already kit-ified: post-install.sh has a guided opt-in
enrollment step; packages ride the pacman batch, while the authfile and
/etc/pam.d edits stay host-local (nothing personal in the repo). fwupd —
already in post-install; #28 covers the recurring check. oomd memory-
pressure kill — declined as too eager for an interactive desktop; swap
pressure only (#15).

## Verified non-issues

Checked and found healthy — recorded so they aren't re-investigated:

- **SSD trim**: `/` mounts with `discard=async` (btrfs default on recent
  kernels), so the disabled `fstrim.timer` is redundant, not a miss.
- **snapper + snap-pac**: timeline snapshots and pacman pre/post snapshots
  are both configured.
- **journald** is persistent (`/var/log/journal` exists).
- **GPU stack is complete**: mesa + vulkan-radeon + all lib32 companions,
  with the virtual-provider ordering handled explicitly in post-install.
- **Rootless podman**: subuid/subgid are configured.
- **Boot security posture**: sshd is pubkey-only on a nonstandard port
  with AllowUsers; credentials and SSH keys are gitignored with gitleaks
  in CI.
- **wpa_supplicant**: absent from the kit lists but a hard dependency of
  NetworkManager — fresh installs get it automatically (not a gap).
- **Terminal/UI fonts**: foot and waybar both use JetBrains Mono Nerd
  Font, which the kit lists install; the otf-commit-mono/monaspace fonts
  explicit on this machine are unused extras.
- **zram/RTC/microcode**: 32 GB zstd zram active (prio 100), RTC in UTC
  (no Windows dual-boot time bug), amd-ucode installed.
- **paru-debug** (from #26): no longer installed on this machine.
