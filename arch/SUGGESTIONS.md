# Arch Install — Suggestions

Ideas for the arch kit (`arch/`) and the installed desktop, grounded in the
current state of the kit and the machine. Nothing here is implemented yet;
each item notes where it would live.

## Security

1. **Add a firewall — the biggest gap.** post-install hardens sshd
   (pubkey-only, port 8631, AllowUsers) but nothing filters traffic: every
   LAN host can reach SSH, the hermes dashboard on 0.0.0.0:9119, and any
   future service. Add an nftables base chain in post-install: default
   drop, allow established/loopback + the LAN subnet (10.0.0.0/24).
   Related: decide whether the hermes dashboard should be LAN-wide at all —
   plain HTTP on 0.0.0.0 also disables browser secure-context features; a
   loopback bind + SSH tunnel is the safer default.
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
   - The AUR recipe (`post-install.sh:258,279`) clones PKGBUILDs at git
     master — same class of exposure; overlapping with item 4's review
     pass, but pinning commits in `packages/aur.txt` closes it fully.

3. **Finish Secure Boot.** post-install's sbctl step is interactive and
   hasn't been run on this machine (sbctl isn't installed). Beyond enrolling
   keys: add the sbctl pacman hook so kernel/systemd-boot updates re-sign
   automatically, otherwise the next kernel update bricks the boot.

4. **AUR upgrade review pass.** The post-install paru recipe builds AUR
   packages from git master. Suggest eyeballing PKGBUILD diffs before
   re-running post-install on the installed machine, or pinning commits in
   `packages/aur.txt` for the small set it installs. (1password already
   verifies its PGP signature — good.)

5. **btrfs scrub timer.** snapper timeline is on, but scrubbing isn't:
   `systemctl enable --now btrfs-scrub@-.timer` (monthly) catches bit rot
   that snapshots would otherwise replicate faithfully.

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

11. **Small sharp tools**: `tshark` (packet inspection when the 2.5GbE
    NIC misbehaves), `xh` (curl with JSON ergonomics), `aria2`
    (resumable/parallel downloads). Plus `ethtool` — already installed
    by hand here for the kit's r8169 link checks; belongs in
    packages/pacman.txt.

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

## Performance / reliability

15. **systemd-oomd (or earlyoom).** 64 GB is plenty, but a runaway
    compilation, browser tab, or greedy game can OOM-freeze the whole box.
    systemd-oomd ships with base systemd — enable it as a user service
    (`systemctl --user enable --now systemd-oomd`), or use earlyoom (AUR)
    for more aggressive SIGTERM-before-swap behavior. Either way, one
    line in post-install.sh and the box degrades instead of locking up.

## Look & feel (joy)

16. **Theme the desktop from the wallpaper.** You already generate seamless
    wallpapers — `wallust` (or pywal) can extract a palette and repaint
    waybar accents, sway `client.focused` borders, and foot colors to
    match. Hook it into `set-wallpaper` so the whole desktop shifts with
    the background.

17. **Restyle the sddm theme.** The login screen is a cloned elarun with a
    swapped background — functional but dated. A minimal custom QML
    matching the waybar palette (dark panel, no user list, clock) would
    make the login feel like the rest of the setup.

18. **pacman.conf cosmetics.** Still at defaults: add `Color` and
    `ILoveCandy` (the pacman progress bar becomes Pac-Man — free joy).
    post-install can write these idempotently.

## Install kit / image generation

19. **Mirrorlist automation.** Add `reflector` + `reflector.timer` so
    pacman always uses fast, fresh mirrors — big `pacman -Syu` runs (and
    the VM test's package-cache seeding) get noticeably faster.
    Verified: reflector is on this machine already (installed by hand,
    timer still off) but absent from every package list.

20. **CI smoke-boot for the ISO.** `arch/test/` is local-only by design,
    but a *separate*, minimal public CI job could boot the built ISO
    headless in QEMU and assert the kernel reaches the archinstall
    environment — catching ISO breakage (e.g. a bad package list) before
    you flash a USB stick. Keep the full VM-test suite local; this is just
    "does it boot".

21. **ISO checksums + reproducible builds.** `build-iso.sh` should emit
    `SHA256SUMS` next to the ISO (and optionally a signed digest once
    sbctl keys exist). Setting `SOURCE_DATE_EPOCH` / normalizing mtimes
    gets close to reproducible ISOs, so two builds of the same commit are
    byte-comparable — a strong tamper check for a security-sensitive image.

## Machine-state gaps — working here, not automated

22. **Nothing enables the PipeWire user units.** packages/pacman.txt
    installs the stack, but no package ships a systemd preset
    (/usr/lib/systemd/user-preset holds only 90-systemd.preset) and
    archinstall's services list enables only NetworkManager — audio works
    on this machine solely because the units were enabled by hand
    (pipewire.socket, pipewire-pulse.socket, pipewire-pulse.service,
    wireplumber.service, p11-kit-server.socket). A fresh install boots
    with no sound (bare pipewire = Dummy Output). post-install already
    has the `sudo -u "$TARGET_USER" env XDG_RUNTIME_DIR=…` pattern —
    enable those five units with it next to the sunshine step.

23. **Hermes Agent is invisible to the kit.** post-install never mentions
    hermes; the dashboard, proxy and gateway live only in hand-written
    units on this machine (~/.config/systemd/user/hermes-{dashboard,
    proxy,gateway}.service + a hermes-dashboard.service.d/
    10-restart-prevent.conf drop-in; all four verified secret-free —
    state lives in ~/.hermes). Add the vendor-installer step (install.sh
    run as $TARGET_USER with -H, gated on the hermes launcher path), ship
    the three units + drop-in in arch/systemd/user/, and enable them —
    with /home/xtc paths templated from $TARGET_USER and the install
    root, not hardcoded. Ties into item 1: the dashboard binds plain
    HTTP on 0.0.0.0:9119.

24. **xorg-xwayland is missing from the package lists.** Explicitly
    installed on this machine and required by nothing (Optional For:
    sway), so a fresh kit install omits it — and X11-only apps (Steam's
    client shell among them) have nothing to run under sway. Add it to
    packages/pacman-gaming.txt.

25. **paccache.timer is never enabled.** pacman-contrib is in the lists
    but nothing turns on its cache trimmer, so /var/cache/pacman/pkg
    grows unbounded (same SSD — @pkg subvol). One line in post-install
    next to the snapper timers: `systemctl enable --now paccache.timer`
    (defaults — weekly, keep 3 versions each — are fine).

26. **The AUR install glob can sweep in -debug artifacts.** The paru
    bootstrap does `pacman -U "$BUILD"/paru/paru-*.pkg.tar.zst` and
    build_aur does `pacman -U "$BUILD/$pkg"/*.pkg.tar.zst`; a debug
    package built alongside gets installed too — this machine carries a
    stray explicit `paru-debug` from exactly that. Anchor both globs to
    the base package name (e.g. paru-[0-9]*.pkg.tar.zst; in build_aur the
    base name is $pkg) and `sudo pacman -Rns paru-debug` on this machine.

27. **Nothing backs anything up.** The NAS exposes a backup share
    (/mnt/proxima/backup, automounted via local-drives) and there is no
    rsync/restic/borg, no timer, no script anywhere — snapper covers bit
    rot and bad updates; it is not a copy of the data. Opt-in kit
    candidate (tool in the kit like local-drives, machine config local):
    a small borg (or plain rsync) timer pushing ~/dot-files, ~/.pi,
    ~/.config and chosen data dirs to the share. Decide the scope before
    automating so it doesn't grow into a whole-system sync project.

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