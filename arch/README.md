# arch/ — Arch Linux desktop build (dev + gaming): design + install kit

Plan for the current desktop: **Windows 11 and Arch Linux on separate NVMe
drives, dual-booted from the firmware menu.** Windows owns the Samsung 980
Pro 1 TB; Arch owns the Crucial P3 1 TB. The Windows drive must never be
an install target. Disconnect it when possible.

Start at [§10](#10-preconfigured-arch-image) for the live installer and
[test/README.md](test/README.md) for KVM. After local confirmation and
password entry the base install runs unattended. Omarchy is out of scope.

This file is both the design doc and the kit manual: §1–§9 and §11–§13 are
the plan, §10 is the buildable install kit. Day-to-day tooling on the
installed desktop is catalogued in [USAGE.md](USAGE.md); every keyboard
shortcut is in [KEYBOARD.md](KEYBOARD.md).

## Target hardware

| Part | Notes for Linux |
|---|---|
| Ryzen 9 5900X (Zen 3) | `amd_pstate` driver, `amd-ucode` |
| Gigabyte B550 Vision D-P | Onboard Intel NICs work in-tree; needs BIOS F10+ for the 5900X |
| 64 GB DDR4-3200 CL16 | Enable XMP in BIOS or it runs at 2133 |
| Samsung 980 Pro 1 TB (M2A, CPU-attached) | Windows only — never repartitioned, never touched by the Arch install |
| Crucial P3 1 TB 2280 (M2B or M2C, chipset slot) | Arch root. PCIe 3.0 x4 — matches the chipset slots exactly, so slot choice costs nothing. QLC, DRAM-less: fine for OS/dev, wrong disk for Steam libraries or VM images |
| 2× Samsung 850 Evo 500 GB SATA | Steam library + Proton prefixes / VMs, builds, scratch |
| 2× Seagate 3 TB 7200rpm | Bulk data — likely NTFS migrating from Windows (§6) |
| AMD Radeon RX 7900 XT | RDNA 3 — amdgpu + RADV work out of the box (§3). Needs recent `linux-firmware` |
| Thermaltake Toughpower GF1 850 W | Headroom for 7900 XT (~355 W) + 5900X |
| LG 27GP950-B 3840×2160 144 Hz | FreeSync Premium Pro (VESA Adaptive-Sync) — VRR works out of the box on AMD (§5). 4K@144 needs DSC over DP 1.4 |

### Why the drives stay where they are

M2A (between the PCIe slots, CPU-attached) is the only PCIe 4.0 x4 M.2 on
B550; M2B/M2C run through the chipset at PCIe 3.0 x4. The 980 Pro is a 4.0
drive — it belongs in M2A, where it already is. The P3 is a 3.0 drive and
can't saturate a chipset slot, so it loses nothing in M2B/M2C. Swapping
them would slow Windows and help Arch zero.

Secure Boot is unaffected by slot placement either way: keys live in
firmware NVRAM and signatures live in each OS's ESP, referenced by
partition GUID — not physical slot. Re-seating drives only changes which
device is `nvme0n1` vs `nvme1n1`, which can reorder boot entries (fix in
BIOS or with `efibootmgr`).

## 1. Before installing

- Update the BIOS to F10+ if it's older (5900X support).
- Enable XMP — DDR4-3200 is pointless at JEDEC 2133.
- Back up the target and save the BitLocker recovery key **off the machine**
  before changing firmware settings. No Windows partition changes are needed.
  Disconnect non-target drives if possible. Do not rely on device numbering.

## 2. Install outline

Arch takes the **whole P3** (wiped):

- **ESP, 1 GB, FAT32** — systemd-boot. Its own drive means Windows updates
  can't clobber it and vice versa: the worst case for any Windows update is
  boot order, never a broken install.
- **LUKS-encrypted root** — btrfs subvolumes `@`, `@home`, plus `@log` and `@pkg`
  (`/var/log`, pacman cache) so churn stays out of snapshots. Snapper
  runs on `@`: hourly timeline + cleanup timers, and `snap-pacman`
  takes pre/post snapshots around pacman transactions.
- **No swap partition** — 64 GB RAM + zram (zram-generator, zstd, ~32 GB).
- Choose a desktop username on the live console. No password is a build input.

After install, `efibootmgr` to confirm Arch's entry exists and is first;
Windows Boot Manager stays a second NVRAM entry. If Windows updates flip
the order, F12 or `efibootmgr -o` fixes it in one step (§8).

## 3. GPU — AMD / RADV

```
mesa                    # OpenGL + VA-API video decode
vulkan-radeon           # RADV — the AMD Vulkan driver
vulkan-tools            # vkcube / vulkaninfo sanity checks
vulkan-mesa-layers
lib32-mesa
lib32-vulkan-radeon
lib32-vulkan-icd-loader
lib32-vulkan-mesa-layers
```

RADV only, never amdvlk (deprecated upstream; two ICDs installed = games
randomly picking drivers). amdgpu and firmware come from the kernel +
`linux-firmware` — nothing to add. Sanity: `vulkaninfo --summary`,
`vkcube`, `vainfo`, `glxinfo -B`.

AMD + wlroots is the best-supported GPU/compositor combo on Wayland — no
quirks. VRR: adaptive sync is enabled in `arch/sway/config`.

## 4. Window manager — sway (dwm-style, Wayland)

The kit originally targeted **river** — dwm's model done properly on
Wayland (tags, dynamic tiling, master/stack, runtime `riverctl` config,
official repos, wlroots-based). (dwl is the literal dwm-on-Wayland option
but is AUR-only and upstream-unmaintained since Aug 2025.)

> **UPDATE (2026-11):** Arch's `river` moved to 0.5.x — a non-monolithic
> rewrite that dropped `riverctl`, breaking the kit's init. The kit now
> targets **sway** (same wlroots toolchain — waybar/foot/wofi/mako/swaybg/
> swaylock/swayidle/grim/slurp all carry over; the init is now the
> declarative `arch/sway/config`). river 0.5.x can be revisited when its
> ecosystem matures.

All companions are official repos, wired in `arch/sway/config`:
waybar (status bar), foot (terminal), wofi (clipboard/keybinding menus;
the app/file/command launcher on Mod+d is a fzf script,
`arch/sway/scripts/launcher`), mako
(notifications), swaybg, swaylock, swayidle, grim+slurp (screenshots),
wl-clipboard+cliphist, playerctl (media keys), brightnessctl, gammastep
(night light), polkit-gnome (privilege prompts), xdg-desktop-portal-wlr
(screen share), xorg-xwayland.

```
sway waybar foot wofi mako swaybg swaylock swayidle grim slurp \
  wl-clipboard cliphist playerctl brightnessctl gammastep \
  polkit-gnome xdg-desktop-portal-wlr xorg-xwayland
```

Recovery fallback if sway ever fights you: `pacman -S plasma-meta sddm
konsole` — one command, and KDE's display config is the easiest place to
debug 4K/DSC/VRR.

## 5. Display — LG 27GP950-B

- 4K @ 144 Hz over **DisplayPort with DSC** (DP 1.4 + DSC). HDMI 2.1 also
  does 4K144 but DP is the reliable path — use DP.
- Pin the mode: `output` line in `arch/sway/config`.
- VRR: enable Adaptive-Sync (the config already does) and the monitor OSD
  if it was off. Verify with Mangohud's frametime graph — jagged floor =
  VRR not engaging.
- HDR: leave off on the desktop; per-game via gamescope if ever needed.

## 6. Storage layout

| Disk | Role |
|---|---|
| 980 Pro (M2A) | Windows — untouched |
| Crucial P3 (M2B/M2C) | ESP + btrfs root — Arch |
| 850 Evo #1 | Steam library + Proton prefixes |
| 850 Evo #2 | VMs / builds / scratch |
| 3 TB ×2 | Bulk data (two volumes or mirrored) |

Windows-side disks:

- NTFS reads/writes fine with the in-kernel `ntfs3` driver. Don't use FUSE
  ntfs-3g except for exotic ACL cases.
- Decide per disk: keep NTFS (Windows-recoverable) or reformat to
  ext4/btrfs once data is migrated. Reformat anything the system touches.
- If Windows uses Fast Startup, disable it (`powercfg /h off`) before
  reading its NTFS volumes from Linux — Linux refuses dirty NTFS.
- Back up before installing or reformatting. Both can destroy existing data.

## 7. Gaming layer (`packages/pacman-gaming.txt`)

Separate file so non-gaming machines skip it:

```
# Gaming — requires [multilib] in /etc/pacman.conf
steam
ttf-liberation          # Steam UI font fix
gamemode                # CPU governor + perf switching
mangohud
lib32-mangohud
lutris                  # GOG/Epic/older Windows titles
protontricks            # per-game winetricks for Proton prefixes
lib32-libpulse          # 32-bit audio in Proton games
```

- Steam launch options pattern: `gamemoderun mangohud %command%`.
- Proton: enable Steam Play for all titles; GE-Proton (protonup-qt, AUR)
  per-game only — Valve Proton is the stability baseline.
- `vm.max_map_count` is already 1048576 on Arch — nothing to tune.
- Controllers: `bluez bluez-utils`; Xbox pads work with stock `xpad`.
- AUR helper: `paru`. Pin AUR to explicit installs — no blanket `paru -Syu`
  on a dev box.
- ntsync is automatic when `/dev/ntsync` exists, but Valve's fsync is
  equal-or-faster — treat as a per-game experiment, not config.
- Kernel anti-cheat titles (Valorant, Fortnite, …) have no Linux build —
  those live in the Windows half of the dual boot.

## 8. Dual-boot operation

Two drives have separate ESPs but share the firmware boot order and keys.

1. **OS selection at the firmware boot menu (F12 on Gigabyte).** Arch's
   systemd-boot defaults to Arch (`timeout 3`); Windows stays a separate
   NVRAM entry. No cross-ESP chainloading, ever.
2. **Windows updates resetting boot order** — re-assert with
   `efibootmgr -o <arch>,<windows>` (entries via `efibootmgr -v`) or just
   pick at F12. Check both entries after firmware changes.
3. **Time skew** — Arch stores hardware clock as UTC; Windows assumes
   local time. Fix once from an **admin PowerShell** in Windows:
   ```
   reg add "HKLM\SYSTEM\CurrentControlSet\Control\TimeZoneInformation" /v RealTimeIsUniversal /t REG_DWORD /d 1 /f
   ```
   Reboot Windows for it to take effect. No change needed on the Arch side.
4. **Fast Startup dirty NTFS** — `powercfg /h off` in Windows if you ever
   mount its data volumes from Linux (§6).

## 9. Secure Boot

The custom USB is unsigned. Plan for recovery before disabling Secure Boot.
Disabled is **not** the same as Setup Mode. Keep the firmware's original
keys and Windows trust chain recoverable; do not blindly clear keys.
Decline the optional enrollment prompt until both OSes boot and you have
reviewed `sbctl status`, the firmware's key set and the EFI binaries to sign.
Noninteractive runs skip enrollment. A key file on disk doesn't prove
firmware enrollment. Check `sbctl verify`, reboot, check `sbctl status`
and test both OSes. A separate initramfs is not a signed unified kernel image.

## 10. Preconfigured Arch image

**Do not reuse older ISOs or sticks.** They may contain plaintext passwords.
Treat old profiles and builder work trees as sensitive too. Rotate any reused
passwords if those copies were exposed. New builds take no password file.
Review `arch/ssh/authorized_keys` first: each matching private key can log
in as root on the live system. Use a trusted network and a reviewed checkout.
Never use a legacy wrapper that requires `user_credentials.json`.

From the repository root, prefer a trusted native Arch builder with `archiso`,
Python and OpenSSH. Set `ARCH_BUILDER` to its SSH alias (default `arch-builder`;
`REMOTE_ISO_HOST` overrides it). Run `bin/arch/remote-iso`. It stages selected
inputs under a private run directory, then asks you to authenticate once for
`sudo mkarchiso -v -r -w ../../work -o out .` from the staged `arch/iso`.
This sources a profile as root and mounts filesystems. Never grant standing sudo.

The builder keeps the latest production image at `~/dot-files-iso/latest.iso`.
`REMOTE_ISO_DIR` overrides the single directory name. `bin/arch/remote-iso --fetch`
only downloads that artifact and verifies SHA-256 before replacing the local
copy. The digest checks transfer integrity, not trust in the builder. A failed
root build may need manual mount inspection and cleanup at the reported path.

Rebuild for changes to the live profile, `archinstall/user_configuration.json`,
generator, or live SSH keys. `iso/packages.x86_64` supplies the live tools;
`iso/packages-bootstrap.txt` adds only git, openssh and networkmanager to the
target. Desktop, gaming and AUR lists are read **after** first boot. These,
Sway and post-install changes do not require a new ISO. For native validation
see [test/README.md](test/README.md). CI boots only to the hostname prompt.

### Kit layout

```
arch/
├── README.md                  ← this file (design §1–§9, §11–§13; kit in §10)
├── USAGE.md                   ← daily tools/scripts: desktop session, waybar helpers, audio, streaming, tmux, fish, maintenance
├── KEYBOARD.md                ← every keyboard shortcut, grouped by layer (sway/tmux/fish/nvim)
├── SUGGESTIONS.md             ← open improvement ideas (canonical registry; "SUGGESTIONS #N" refs)
├── HERMES-RESTORE.md          ← Hermes gateway backup/restore runbook
├── HERMES-DISCORD.md          ← Hermes Discord integration notes
├── build-iso.sh               ← build the ISO in a container (docker, else podman; no Arch install needed)
├── find-usb.sh                ← list USB/removable disks to find the device id
├── flash-usb.sh               ← write the built ISO to the device YOU pass in
├── aur-build.sh               ← build + install AUR packages (recursive deps, PGP-aware)
├── post-install.sh            ← run on the INSTALLED system (sudo): GPU/gaming/dotfiles/sshd/nftables/sddm/sway/streaming/update-nudge
├── setup-hermes-gateway.sh    ← opt-in Hermes gateway as a systemd user service over SSH
├── local-drives               ← data drive automount from /etc/dot-files/drives.tsv (host-local, never committed; opt-in after first apply)
├── verify-install.sh          ← run as your user after install: health check
├── ssh/authorized_keys        ← pubkeys for the live ISO session (copied at build) and the source for user keys on installed systems
├── systemd/                   ← system + user units (timers, hermes TLS bridge, etc.)
├── llama/                     ← llama.cpp runtime: models.txt (pull manifest) + models.ini (serving presets)
├── starlink-tui/              ← Rust TUI for the Starlink dish status
├── wallust/
│   ├── wallust.toml           ← wallpaper palette extraction (feeds waylust theming)
│   └── templates/colors.json  ← palette dumped as JSON for arch/sway/scripts/waylust
├── sway/
│   ├── config                 ← sway WM config (keybinds, autostart, 4K144 VRR)
│   ├── foot.ini               ← terminal config
│   ├── wallpapers/            ← default wallpapers (host-local state overrides)
│   └── scripts/               ← autotile, screensaver, idle-gate, screenshots, wallpapers, waylust
├── archinstall/
│   └── user_configuration.json   ← archinstall 4.x layout, packages and services
├── test/                      ← LOCAL-ONLY guest harness (never boots in CI; scripts self-guard; its offline contract tests run in CI via the tests/ suites) — see test/README.md
└── iso/                       ← custom archiso profile
    ├── profiledef.sh
    ├── packages.x86_64           ← packages on the LIVE ISO only
    └── airootfs/root/installer.py ← tty1 prompts, disk checks and encrypted install
```

### Build the ISO (in a container — works from macOS or Linux)

```bash
./arch/build-iso.sh          # build; ISO lands in arch/iso/out/
./arch/build-iso.sh --shell  # interactive container for poking around
```

- Uses the official `archlinux:latest` image; needs docker, or podman
  (native Arch desktops). Rootless podman cannot mount into the airootfs
  chroot, so the script elevates **only the build container** via sudo
  (prep stays user-owned). The mkarchiso work tree mounts as a tmpfs
  (`--tmpfs /work`, 12g ceiling — a ceiling, not a reservation), so the
  squashfs pass runs from RAM. On macOS, Docker Desktop (or colima) must
  be running. On Apple Silicon it runs amd64 via Rosetta
  (`--platform linux/amd64` + `seccomp=unconfined` + pacman
  `--disable-sandbox` — emulation quirks already handled by the script).
- The container is **privileged**. Use trusted inputs only. Build work is
  ephemeral; the package cache persists. `--prep-only` prepares inputs
  without Docker or root; it does not build or validate a bootable image.

### Flash the USB (no Linux required)

```bash
./arch/find-usb.sh           # identify the USB stick's device id
./arch/flash-usb.sh /dev/rdisk4   # macOS — you supply the device
./arch/flash-usb.sh /dev/sdb      # Linux — you supply the device
```

Use `find-usb.sh` to look up the device before flashing. The script requires a
whole device and overwrites it without prompting. On macOS it ejects the stick
after writing. On Linux it flushes the write before reporting completion.
Boot via F12 on the Gigabyte board.

### Install flow (dedicated-drive dual boot: Arch on the Crucial P3, Windows untouched on its own 980 Pro)

1. Boot in UEFI mode with networking. Enter a hostname or accept a suggestion
   from `iso/airootfs/root/hostnames.txt`. Review models and serials. Protect
   other disks, then type and retype the whole target path. No default target.
   The installer refuses the 980 Pro, protected aliases, Windows markers,
   mounted or mapped devices, LUKS signatures and LUKS or dm-crypt GPT types.
   An unmounted Linux partition by itself does **not** protect a disk.
   If uncertain, **Ctrl+C before the final Enter**.
2. Enter the desktop username and confirm separate login and LUKS passwords
   on tty1 (US keyboard). Credentials are passed via a private file in `/run`
   and removed on exit. The final Enter wipes the selected disk. Wait for
   `Encrypted root, ESP and initramfs checked`. Only a reboot tests unlock.
   On failure inspect `/var/log/archinstall/install.log` on the live system.
   There is no automatic retry or second partitioner.
3. Remove the USB, reboot, unlock and log in at the TTY. Clone the reviewed
   repository as your user, not root. Check the revision and public keys.
   Production can fast-forward from upstream; unpushed edits aren't included.

   ```bash
   git clone https://github.com/kirkelifson/dot-files.git ~/dot-files
   cd ~/dot-files/arch
   sudo bash post-install.sh
   ```

4. Review the summary and `/var/log/post-install-YYYY-MM-DD.log` before
   rebooting. This root step changes system packages, boot order, SSH
   (user keys only, TCP 8631), firewall, desktop and streaming services.
   Retain console access. Hermes setup is [opt-in](USAGE.md#hermes-on-arch).
5. Reboot, sign in to Sway and run `bash ~/dot-files/arch/verify-install.sh`
   as your desktop user. Its exit code is the failure count. Check warnings
   and perform the physical checks in §13.

## 11. 5900X tuning

- `amd_pstate=active` is the kernel default — confirm:
  `cat /sys/devices/system/cpu/amd_pstate/status`.
- Governor: `power-profiles-daemon` — `performance` for sessions,
  `balanced` otherwise; gamemode handles in-game switching.
- `corectrl` (CoreCtrl): CPU **and GPU** control, fan curves, per-app
  profiles, undervolt on AMD — it does control the GPU on this build
  (relevant given PSU headroom discussions).
- `lm_sensors` + `sensors-detect` once — k10temp gives Tctl for the
  desktop/overlay display.

## 12. What NOT to add

- **Grub / rEFInd** — systemd-boot + firmware menu is enough, and sbctl
  integration is systemd-boot-first.
- **Anything on the Windows ESP** — never chainload, mount, or repair it
  from Arch; keep each OS on its own drive.
- **nouveau** — irrelevant on AMD, listed so nobody re-adds it.
- **amdvlk** on the RADV path.
- **Custom kernels (TKG/CachyOS patches)** — stock, or `linux-zen` if
  frame pacing ever bothers; patch sets rot.
- **LUKS retrofit** — the kit encrypts root during installation. The ESP
  remains unencrypted. Secure Boot is a separate decision (§9).

## 13. Order of operations

1. Back up and check firmware (§1), then validate the kit in KVM and follow §10.
2. On hardware, check `vulkaninfo --summary`, 144 Hz, VRR, sound, keyboard
   unlock, SSH from a second LAN host, streaming and `gamemoderun`.
3. Test the Windows boot entry with F12, verify clocks (§8), and consider
   Secure Boot separately (§9). Only then configure additional storage (§6).

## Omarchy — separate machine, out of scope

Recorded here so it doesn't get re-litigated inside the kit sections:

- Omarchy lives on the 13" MacBook only. This kit targets the desktop
  build and never ships Omarchy config.
- The shared dot-files `./install` still supports plain Arch directly
  (pacman path); its Omarchy detection is automatic and only *preserves*
  Omarchy-managed configs when Omarchy is present — it never adds
  Omarchy to a machine, and skipping the preserve logic is what a
  non-Omarchy install does by default.
- Don't add Omarchy packages, themes, or management to `packages/` or
  post-install.sh; the desktop build is plain Arch (see §12).
