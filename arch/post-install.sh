#!/bin/bash
# post-install.sh — dot-files Arch desktop finishing pass.
# Run ON THE INSTALLED SYSTEM (as the user with sudo), not from the live ISO.
# Source: ~/dot-files/arch/post-install.sh — see ../README.md for the full plan.
set -euo pipefail

# Canonical kit dir — the directory holding THIS script and local-drives.
# Resolve it BEFORE the `cd /home/$TARGET_USER/dot-files` below changes cwd:
# a relative invocation (`sudo ./post-install.sh` from arch/) makes
# ${BASH_SOURCE[0]} resolve against whatever cwd the script is currently in,
# so the late "$KIT_DIR/local-drives" install saw the REPO ROOT instead of
# arch/ (hit live 2026-12-04). Piped/eval'd runs (no script path) fall back
# to the guaranteed checkout at the consumption site.
KIT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-$0}")" 2>/dev/null \
  && pwd -P)"

REPO_URL="https://github.com/kirkelifson/dot-files.git"
# Sunshine (Moonlight stream host): upstream pulled its packages from the
# official repos/AUR ecosystem, so the supported Arch path is their prebuilt
# release asset. Pinned tag + SHA256 — bump BOTH together when upgrading
# (recompute the hash from the release page, never from the URL alone).
SUNSHINE_VER="2026.914.233613"
SUNSHINE_SHA256="17eb8c4d823a2693038f40aeeab56943ef0d5d6ace8ac90b3693905b0acbba87"
SUNSHINE_URL="https://github.com/SunshineStream/Sunshine/releases/download/v${SUNSHINE_VER}/sunshine-${SUNSHINE_VER}-1-x86_64.pkg.tar.zst"
# Plexamp (Plex music client): Arch repos/AUR wraps are stale (4.13.x vs the
# current stable), so the pin + SHA256 release-asset pattern from Sunshine
# applies — bump BOTH values together when re-seeding (recompute the hash
# from the downloaded AppImage, never from the URL alone). Switch to an AUR
# wrapper if one ever tracks upstream again (arch/SUGGESTIONS.md item 19).
# 5.0.2 is the STABLE channel release — re-pin from stable, not beta.
# This pin seeds FIRST INSTALLS only: Plexamp installs user-space and
# self-updates via its own in-app updater afterward.
PLEXAMP_VER="5.0.2"
PLEXAMP_SHA256="9249aec1911c31166111cb2815234600f65abea2d6404ce43f36dd05d421322d"
PLEXAMP_URL="https://plexamp.plex.tv/desktop/Plexamp-${PLEXAMP_VER}-x86_64.AppImage"

# pacman flags every call here wants. --ask 4 deliberately NOT used (see
# the man page: question numbers can change and auto-answer the WRONG
# prompt); the vulkan-radeon-before-mesa ordering below handles the
# provider conflict that used to motivate it.
pacman_install() {
  pacman -S --needed --noconfirm "$@"
}

# link_managed DST→SRC symlink idiom used throughout: move any pre-existing
# REAL file/dir aside (never overwritten — ln -sfn over a real dir is a
# docile no-op, so content would silently stay stale), then symlink.
link_managed() {
  local src="$1" dst="$2"
  [[ -e $dst && ! -L $dst ]] && mv "$dst" "$dst.pre-symlink"
  ln -sfn "$src" "$dst"
}

step() { printf '\n\033[1;34m[+]\033[0m %s\n' "$*"; }
WARNS=0 FAILS=0
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; WARNS=$((WARNS+1)); }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; FAILS=$((FAILS+1)); exit 1; }

# systemctl enable --now with warn-not-die per unit: optional services must
# not abort the run, one failed unit must not hide the others, and the
# warning always carries the manual command. sddm must not start here.
enable_system_unit() {
  local unit
  for unit in "$@"; do
    systemctl enable --now "$unit" 2>/dev/null \
      || warn "could not enable $unit — run: sudo systemctl enable --now $unit"
  done
}

# Install per-user links on disk even before the first login. Do not create a
# session or enable lingering just to talk to a manager that isn't running.
enable_user_unit() {
  local unit source runtime
  runtime="/run/user/$(id -u "$TARGET_USER")"
  local -a user_env=(sudo -H -u "$TARGET_USER" env "XDG_RUNTIME_DIR=$runtime")
  for unit in "$@"; do
    source=$unit
    # The kit's own units are linked from outside the unit search path.
    if [[ -f /home/$TARGET_USER/dot-files/arch/systemd/user/$unit ]]; then
      source="/home/$TARGET_USER/dot-files/arch/systemd/user/$unit"
    fi
    if ! "${user_env[@]}" SYSTEMCTL_INSTALL_CLIENT_SIDE=1 systemctl --user --no-reload enable "$source"; then
      warn "could not enable user unit $unit — run: systemctl --user enable $source"
      continue
    fi
    [[ -S $runtime/bus ]] || continue
    "${user_env[@]}" systemctl --user daemon-reload || warn "could not reload user manager for $unit"
    case $unit in
      *Sunshine.service|sunshine.service|sway-session-save.timer|waybar-alerts.service|yk-pin-watch.service) continue ;;
    esac
    "${user_env[@]}" systemctl --user start "$unit" || warn "$unit enabled but not started — check at next login"
  done
}

# Download a pinned release asset and verify its SHA256. Both happen inside
# a PRIVATE mktemp dir — never a predictable /tmp path a local user can
# pre-plant as a symlink (root would follow it). On success the asset path
# is in PINNED_ASSET and its dir in PINNED_ASSET_DIR; the caller removes
# PINNED_ASSET_DIR when done. Download/checksum failures die, naming the tool.
fetch_pinned_asset() {
  local name="$1" ver="$2" sha="$3" url="$4" dir asset
  dir=$(mktemp -d)
  asset="$dir/$(basename "$url")"
  curl -fsSL "$url" -o "$asset" \
    || { rm -rf "$dir"; die "could not download $name ${ver} — check the release tag"; }
  printf '%s  %s\n' "$sha" "$asset" | sha256sum -c - >/dev/null \
    || { rm -rf "$dir"; die "$name checksum mismatch — asset does not match the pinned hash, NOT installing"; }
  PINNED_ASSET="$asset"
  PINNED_ASSET_DIR="$dir"
}

[[ $EUID -eq 0 ]] || die "Run with sudo (sudo bash post-install.sh)."

# Log the whole run to /var/log (same-day re-runs append) while keeping the
# terminal output live, then print a WARN/FAIL summary at exit — the same
# shape as verify-install.sh's "Result:" line, so warnings aren't lost in
# scrollback on install day.
LOG="/var/log/post-install-$(date +%F).log"
exec > >(tee -a "$LOG") 2>&1
# Shellcheck can't see the rc=$? assignment inside a quoted trap string
# (SC2154), so the summary lives in a function where it can.
post_install_summary() {
  rc=$?
  printf '\n\033[1;36m==\033[0m post-install summary: %d warn(s), %d fail(s) — full log: %s\n' \
    "$WARNS" "$FAILS" "$LOG"
  exit "$rc"
}
trap post_install_summary EXIT
# Unguarded command failures (set -e exits) count as fails; guarded ones
# already go through warn()/die().
trap 'FAILS=$((FAILS+1))' ERR

# Target user: SUDO_USER (whoever invoked sudo — the right answer under the
# documented `sudo ... bash post-install.sh` run), falling back to the first
# real /home user only for root-login contexts; overridable with
# TARGET_USER=<name> (e.g. sudo TARGET_USER=xtc bash post-install.sh).
# SUDO_USER=root (sudo typed from a root shell) is NOT a provisioning
# target — this kit provisions the desktop user, never root.
if [[ -z ${TARGET_USER:-} ]]; then
  [[ ${SUDO_USER:-} != root ]] && TARGET_USER="${SUDO_USER:-}"
fi
if [[ -z ${TARGET_USER:-} ]]; then
  for d in /home/*; do
    u="${d##*/}"
    [[ "$u" == "lost+found" || "$u" == .* ]] && continue
    TARGET_USER="$u"
    break
  done
fi
id "$TARGET_USER" >/dev/null 2>&1 || die "Could not determine the target user (guessed: '${TARGET_USER:-none}'). Re-run with: sudo TARGET_USER=<name> bash post-install.sh"
step "Target user: $TARGET_USER"
TREE="/home/$TARGET_USER/dot-files"
case ${DOTFILES_VM_TEST:-0} in
  0) ;;
  1)
    # The harness supplies a tracked-file snapshot, not a git repository.
    # Reject a bad handoff before changing packages; never fall back to upstream.
    if ! virt=$(systemd-detect-virt --vm) || [[ $virt != qemu && $virt != kvm ]]; then
      die "DOTFILES_VM_TEST=1 is only for a QEMU/KVM guest"
    fi
    KIT_DIR="$TREE/arch"
    [[ -x $TREE/install && -s $KIT_DIR/post-install.sh && -s $KIT_DIR/verify-install.sh ]] \
      || die "Missing VM test checkout at $TREE"
    ;;
  *) die "DOTFILES_VM_TEST must be 0 or 1" ;;
esac

step "Multilib repository"
if ! grep -q '^\[multilib\]' /etc/pacman.conf; then
  # Uncomment the multilib block (header + its Include line, idempotent)
  sed -i '/^#\[multilib\]/{N;s/^#\[multilib\]\n#Include = \(.*\)$/[multilib]\nInclude = \1/}' /etc/pacman.conf
  # Verify the multilib block now has both header and Include (SC2015-safe form)
  if ! { grep -q '^\[multilib\]' /etc/pacman.conf \
         && grep -A1 '^\[multilib\]' /etc/pacman.conf | grep '^Include' >/dev/null; }; then
    die "Could not enable [multilib] in /etc/pacman.conf — enable it by hand (uncomment [multilib] and its Include line)."
  fi
  warn "Enabled [multilib] in /etc/pacman.conf."
fi
pacman -Syu --noconfirm

step "pacman.conf: ParallelDownloads = 10"
# Idempotent: archinstall leaves the stock "#ParallelDownloads = 5" (some
# images uncomment it); handle both shapes.
if grep -q '^ParallelDownloads' /etc/pacman.conf; then
  sed -i 's/^ParallelDownloads.*/ParallelDownloads = 10/' /etc/pacman.conf
else
  sed -i 's/^#ParallelDownloads.*/ParallelDownloads = 10/' /etc/pacman.conf
fi
grep -q '^ParallelDownloads = 10' /etc/pacman.conf \
  || warn "could not set ParallelDownloads = 10 — edit /etc/pacman.conf by hand"

# GPU driver FIRST: packages below (mangohud, gaming stack) depend on the
# virtual `vulkan-driver`, and pacman resolves virtual deps to the
# alphabetically-first provider — without vulkan-radeon installed first it
# picks nvidia-utils. Full-AMD build: make RADV the provider from the start.
step "GPU driver (AMD — RADV via mesa; amdgpu is in the kernel, nothing DKMS)"
pacman -S --needed --noconfirm mesa vulkan-radeon vulkan-tools vulkan-mesa-layers \
  lib32-mesa lib32-vulkan-radeon lib32-vulkan-icd-loader lib32-vulkan-mesa-layers libva-utils

step "Dot-files: prepare checkout"
if [[ ${DOTFILES_VM_TEST:-0} == 1 ]]; then
  echo "  Using the staged VM test checkout at $TREE (no clone/pull)."
elif [[ -d $TREE ]]; then
  [[ -e $TREE/.git ]] || die "$TREE is not a git checkout"
  sudo -u "$TARGET_USER" git -C "$TREE" pull --ff-only || warn "git pull failed — using existing checkout"
else
  sudo -u "$TARGET_USER" git clone "$REPO_URL" "$TREE"
fi
cd "$TREE"

# Preflight: the kit files post-install (and the session it sets up) need,
# checked BEFORE any package installs. Report ALL missing files at once.
missing=()
[[ -f arch/ssh/authorized_keys ]] \
  || missing+=("arch/ssh/authorized_keys — sshd gets hardened pubkey-only; without keys you cannot ssh in")
[[ -f arch/sway/config ]] || missing+=("arch/sway/config — sway session config")
[[ -f arch/sway/foot.ini ]] || missing+=("arch/sway/foot.ini — foot terminal config")
[[ -s arch/iso/airootfs/root/installer.py ]] || missing+=("arch/iso/airootfs/root/installer.py — keyboard hook helper")
ls arch/sway/scripts/shot-* >/dev/null 2>&1 || missing+=("arch/sway/scripts/shot-* — screenshot scripts")
[[ -f packages/pacman.txt ]] || missing+=("packages/pacman.txt — installed-system package list")
[[ -f packages/pacman-gaming.txt ]] || missing+=("packages/pacman-gaming.txt — gaming package list")
if (( ${#missing[@]} )); then
  echo "error: post-install preflight failed — ${#missing[@]} required file(s) missing from $PWD:" >&2
  printf '  - %s\n' "${missing[@]}" >&2
  echo "(git -C $PWD pull first, or push arch/ from the repo you maintain and re-clone)" >&2
  exit 1
fi

pacman_install - < <(sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' packages/pacman.txt)

step "Gaming packages"
pacman_install - < <(sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' packages/pacman-gaming.txt)

step "zram (zram-generator, zstd, 32 GB)"
cat > /etc/systemd/zram-generator.conf <<'EOF'
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
EOF
enable_system_unit systemd-zram-setup@zram0.service

step "Snapper: root snapshot timeline (hourly) + cleanup"
if [[ ! -f /etc/snapper/configs/root ]]; then
  pacman -S --needed --noconfirm snapper
  snapper -c root create-config / || warn "snapper create-config failed — set up by hand (Arch Wiki: Snapper)"
fi
if [[ -f /etc/snapper/configs/root ]]; then
  # Tighten retention — the 10/10/10/10 default is heavy on a busy root
  for kv in HOURLY:5 DAILY:7 WEEKLY:0 MONTHLY:0 YEARLY:0; do
    key="TIMELINE_LIMIT_${kv%%:*}"
    sed -i "s/^$key=.*/$key=\"${kv#*:}\"/" /etc/snapper/configs/root
  done
  enable_system_unit snapper-timeline.timer snapper-cleanup.timer
fi

step "Maintenance timers: btrfs scrub (monthly) + pacman cache trim (weekly)"
enable_system_unit btrfs-scrub@-.timer paccache.timer

step "Cron scheduler (user crontabs — crontab -e)"
enable_system_unit cronie.service

step "systemd-oomd: kill the user slice when swap runs out (runaway memory)"
enable_system_unit systemd-oomd.service
# oomd does nothing without a ManagedOOM* property on a target unit. Swap-
# pressure kill (not memory-pressure): zram is 32 GB, so swap effectively
# full = genuinely out of memory; memory-pressure kills would be far too
# eager for an interactive desktop.
mkdir -p /etc/systemd/system/user@.service.d
cat > /etc/systemd/system/user@.service.d/10-oomd.conf <<'EOF'
# Written by arch/post-install.sh — systemd-oomd kills this user slice when
# swap is effectively exhausted, rescuing the box from OOM-freeze.
[Service]
ManagedOOMSwap=kill
EOF
systemctl daemon-reload 2>/dev/null || true

step "reflector: weekly mirrorlist refresh, US + EU mirrors only"
if pacman -Q reflector >/dev/null 2>&1; then
  # Country names must match `reflector --list-countries` exactly — an
  # unknown name makes the run fail and the timer logs an error instead.
  cat > /etc/xdg/reflector/reflector.conf <<'EOF'
# Written by arch/post-install.sh — US + EU pool only, https, rate-sorted.
--save /etc/pacman.d/mirrorlist
--country "United States,Germany,France,Netherlands,Sweden,Denmark,Poland,Czechia,Austria,Switzerland,United Kingdom,Ireland,Spain,Italy,Belgium,Norway,Finland"
--protocol https
--latest 20
--sort rate
EOF
  enable_system_unit reflector.timer
else
  warn "reflector missing (packages/pacman.txt) — mirrorlist automation skipped"
fi

step "SMART monitoring: smartd self-tests (short daily 02:00, long Mondays 06:00)"
if pacman -Q smartmontools >/dev/null 2>&1; then
  # Managed file — post-install owns it; results land in the journal
  # (journalctl -u smartd). -n standby,q leaves spun-down disks alone
  # until the scheduled test wakes them.
  cat > /etc/smartd.conf <<'EOF'
# Written by arch/post-install.sh — monitors every SMART-capable disk.
DEVICESCAN -a -n standby,q -s (S/../.././02|L/../.././01)
EOF
  enable_system_unit smartd.service
else
  warn "smartmontools missing (packages/pacman.txt) — SMART monitoring skipped"
fi

step "systemd-boot: 3s timeout, Arch default"
CONF="/boot/loader/loader.conf"
printf 'timeout 3\ndefault arch.conf\n' > "$CONF"
bootctl update --no-variables 2>/dev/null || bootctl install --no-variables

step "Fallback initramfs (archinstall only builds 'default'; re-enable fallback)"
# Older installations may predate the ISO's ensure_keyboard. Inspect only
# the active array, and include keyboard drivers before autodetect/unlock.
MKCONF=/etc/mkinitcpio.conf
HOOK_CHANGE=$(python3 -IB - "$TREE/arch/iso/airootfs/root/installer.py" "$MKCONF" <<'PY'
from pathlib import Path
import runpy, sys

adjust_keyboard = runpy.run_path(sys.argv[1])['adjust_keyboard']
if adjust_keyboard(Path(sys.argv[2])):
    print('changed')
PY
) || die "Cannot verify keyboard/unlock hooks in $MKCONF"
PRESET=/etc/mkinitcpio.d/linux.preset
FALLBACK=/boot/initramfs-linux-fallback.img
if grep -q "^PRESETS=('default')$" "$PRESET" 2>/dev/null; then
  sed -i "s/^PRESETS=('default')$/PRESETS=('default' 'fallback')/" "$PRESET"
  sed -i 's/^#fallback_image/fallback_image/' "$PRESET"
fi
grep -Eq '^PRESETS=\([^#)]*\bfallback\b' "$PRESET" || die "Missing fallback preset in $PRESET"
if [[ -n $HOOK_CHANGE || ! -s $FALLBACK || $PRESET -nt $FALLBACK || $MKCONF -nt $FALLBACK ]]; then
  mkinitcpio -P || die "Failed to rebuild initramfs — resolve before rebooting"
  [[ -s $FALLBACK ]] || die "mkinitcpio did not create $FALLBACK"
  echo "  Initramfs rebuilt with keyboard and fallback."
fi

step "Boot order: Arch first, Windows second"
ARCH_ID=$(efibootmgr | awk '/Linux Boot Manager/{print $1; exit}' | sed 's/Boot0*//; s/\*//')
WIN_ID=$(efibootmgr | awk '/Windows Boot Manager/{print $1; exit}' | sed 's/Boot0*//; s/\*//')
if [[ -n ${ARCH_ID} && -n ${WIN_ID} ]]; then
  efibootmgr -o "${ARCH_ID},${WIN_ID}"
  echo "Boot order: Arch (${ARCH_ID}) -> Windows (${WIN_ID})"
else
  warn "Could not determine both boot entries; fix with: efibootmgr -o <arch>,<windows>"
fi

step "Windows clock: RealTimeIsUniversal (fixes time skew)"
# Run this in Windows once (admin PowerShell), not here:
warn "In Windows (admin): reg add \"HKLM\\SYSTEM\\CurrentControlSet\\Control\\TimeZoneInformation\" /v RealTimeIsUniversal /t REG_DWORD /d 1 /f"

step "Secure Boot (sbctl) — interactive"
# A key directory (including a partial/legacy setup) does not prove enrollment.
# Never replace existing keys or silently enroll them a second time.
if [[ -d /var/lib/sbctl/keys || -d /usr/share/sbctl/keys ]]; then
  echo "  Existing sbctl keys — skipping key creation and enrollment."
  sbctl status || warn "Cannot read Secure Boot status. Check the firmware before enabling it."
  sbctl verify || warn "Review sbctl verify before enabling Secure Boot."
else
  # Detached/automated runs (stdin not a tty) must not die here: a bare
  # `read` hits EOF, set -e aborts the script, and every step after this
  # one (sshd hardening, nftables, user timers) never runs.
  if [[ -t 0 ]]; then
    read -rp "Set up Secure Boot now? [y/N] " SB
  else
    warn "No interactive terminal — Secure Boot setup skipped (re-run post-install interactively to enroll)."
    SB=n
  fi
  if [[ ${SB,,} == y ]]; then
    pacman -S --needed --noconfirm sbctl
    sbctl status || true
    sbctl create-keys
    # Preserve firmware certificates. Verify Windows trust separately (§9).
    sbctl enroll-keys --firmware-builtin
    sbctl sign -s /boot/vmlinuz-linux
    sbctl sign -s /boot/EFI/BOOT/BOOTX64.EFI
    sbctl sign -s /boot/EFI/systemd/systemd-bootx64.efi
    sbctl verify
    warn "Reboot into firmware, confirm Secure Boot is ON, then check: sbctl status && vulkaninfo --summary"
    warn "AMD-only build: amdgpu is in-tree, so no module-signing work under lockdown."
  else
    warn "Skipped. Review Secure Boot separately — arch/README.md §9."
  fi
fi

step "SSH: LAN-only, port 8631, pubkey auth only"
SSHD_DIR=/etc/ssh/sshd_config.d
install -d -m 755 "$SSHD_DIR"
# Never bake ListenAddress in: the IP is whatever DHCP handed out on run
# day, and a stale address makes sshd fail to bind at every boot (seen in
# the field). Port 8631 + pubkey-only + AllowUsers is the hardening; bind
# all interfaces and let the nftables step below enforce LAN-only inbound.
# Gated on a managed marker, not mere existence: a killed run can leave an
# EMPTY file behind (the `cat >` redirect creates it, then the session dies
# before the heredoc lands) — an empty conf means sshd keeps port 22 and the
# kit's LAN-only hardening silently never applies. Delete the file to have
# the kit regenerate it.
HARD_CONF="$SSHD_DIR/10-lan-hardening.conf"
if grep -q "Managed by dot-files" "$HARD_CONF" 2>/dev/null; then
  echo "  $HARD_CONF already present — left untouched (edit it by hand if needed)."
else
  [[ -e $HARD_CONF ]] && warn "$HARD_CONF exists but is not kit-managed (empty/corrupt from a killed run?) — regenerating it."
  rm -f "$HARD_CONF"
  LISTEN="# ListenAddress intentionally not set — a baked-in DHCP address goes stale and breaks sshd at boot"
  warn "sshd will listen on all interfaces (LAN-only binding is fragile with DHCP — use a firewall)."
  cat > "$HARD_CONF" <<EOF
# Managed by dot-files arch/post-install.sh
Port 8631
${LISTEN}
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
X11Forwarding no
MaxAuthTries 3
AllowUsers ${TARGET_USER}
EOF
fi
AK_SRC="/home/$TARGET_USER/dot-files/arch/ssh/authorized_keys"
if [[ -f "$AK_SRC" ]] && grep -Eq '^(ssh-|ecdsa-|sk-)' "$AK_SRC"; then
  install -d -o "$TARGET_USER" -g "$TARGET_USER" -m 700 "/home/$TARGET_USER/.ssh"
  # Create authorized_keys only if absent — never clobber host-local edits.
  AK_DST="/home/$TARGET_USER/.ssh/authorized_keys"
  if [[ -e $AK_DST ]]; then
    echo "  $AK_DST already exists — left untouched (add keys to it directly)."
  else
    install -o "$TARGET_USER" -g "$TARGET_USER" -m 600 "$AK_SRC" "$AK_DST"
    echo "Installed $(grep -cE '^(ssh-|ecdsa-|sk-)' "$AK_SRC") authorized key(s) for $TARGET_USER."
  fi
else
  warn "No public keys in ${AK_SRC} — add keys there, then re-run this step"
fi
# User keypair for outbound ssh / the agent: ed25519 (elliptic) plus the
# post-quantum hybrid ML-DSA-44+Ed25519 (mainline OpenSSH has no pure PQ
# signature key; experimental in 10.4, enabled by default from 10.6, and
# preferred in 10.7). Gated on absence so a
# re-run never clobbers existing keys. No passphrase: nothing here prompts.
install -d -o "$TARGET_USER" -g "$TARGET_USER" -m 700 "/home/$TARGET_USER/.ssh"
# `hostname` is an inetutils binary the minimal bootstrap doesn't carry —
# /etc/hostname is always there (systemd manages it).
KEY_COMMENT="$TARGET_USER@$(< /etc/hostname)"
for keypair in id_ed25519:ed25519 id_mldsa44_ed25519:mldsa44-ed25519; do
  KEY_NAME=${keypair%%:*}
  KEY_TYPE=${keypair##*:}
  KEY_FILE="/home/$TARGET_USER/.ssh/$KEY_NAME"
  if [[ -e $KEY_FILE ]]; then
    echo "  $KEY_FILE already present — left untouched."
  elif ssh-keygen -t "$KEY_TYPE" -N "" -q -f "$KEY_FILE" -C "$KEY_COMMENT"; then
    chown "$TARGET_USER:$TARGET_USER" "$KEY_FILE" "$KEY_FILE.pub"
    chmod 600 "$KEY_FILE"
    echo "Generated $KEY_TYPE key: $KEY_FILE"
  else
    warn "ssh-keygen -t $KEY_TYPE failed (OpenSSH too old for PQ keys?) — continuing without it"
  fi
done
# -T includes syntax validation. Require effective values, including *all*
# additive Port/AllowUsers directives, before changing a running listener.
# OpenSSH 10.7 dump mode prints directives in mixed case ("Port 8631") where
# 10.6 and earlier were all lowercase — normalize so the checks below are
# version-independent. pipefail makes an sshd failure still fail the pipeline.
SSH_CONFIG=$(sshd -T | tr '[:upper:]' '[:lower:]') || die "sshd config test failed — check $HARD_CONF"
for expected in 'port 8631' "allowusers $TARGET_USER" 'pubkeyauthentication yes' \
    'passwordauthentication no' 'kbdinteractiveauthentication no' 'permitrootlogin no' \
    'x11forwarding no' 'maxauthtries 3'; do
  [[ $(grep "^${expected%% *} " <<< "$SSH_CONFIG") == "$expected" ]] \
    || die "sshd -T: expected '$expected' — check Include order and other sshd directives"
done
systemctl enable sshd.service
# Reload only the listener, including on units with no ExecReload. Existing
# SSH sessions must survive the transition away from the bootstrap port.
if systemctl is-active --quiet sshd; then
  systemctl reload sshd || systemctl kill --kill-whom=main --signal=HUP sshd.service
else
  systemctl start sshd
fi
for attempt in {1..10}; do
  if ss -Hltnp | awk '/"sshd",/ {if ($4 ~ /:8631$/) found=1; else other=1} END {exit !found || other}'; then
    break
  fi
  (( attempt < 10 )) || die "sshd is not listening exclusively on 8631 — check systemctl status sshd"
  sleep 1
done

step "nftables: enforce LAN-only inbound (ssh 8631, Sunshine, avahi)"
# The host firewall makes the "LAN-only" claim real on the box itself, not
# just at the gateway. Policy: default-drop inbound; allow from private v4
# ranges (RFC1918 + CGNAT 100.64/10 for Tailscale/WG NAT) the ports this kit
# actually serves — sshd 8631/tcp, Sunshine 47984/47989/47990/48010 tcp +
# 47998-48002,48010 udp, avahi 5353 — plus what connectivity requires
# (established, ICMP, DHCP client replies, IPv6 NDP). Other inbound IPv6 is
# dropped: "LAN" is only expressible for v4, so v6 stays outbound-only.
# Applied after sshd is up; established connections are allowed first, so
# the session this script runs over survives. A marker or a policy on one
# chain is NOT proof that the rest of the configuration is unmodified.
NFT_CONF=/etc/nftables.conf
NFT_RULES=$(cat <<'EOF'
#!/usr/sbin/nft -f
# Managed by dot-files arch/post-install.sh — delete to regenerate.
flush ruleset

table inet filter {
    set private_v4 {
        type ipv4_addr
        flags interval
        elements = { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 100.64.0.0/10 }
    }

    chain input {
        type filter hook input priority filter; policy drop;
        iifname "lo" accept
        ct state established,related accept
        ct state invalid drop
        # DHCP client (initial replies arrive from 0.0.0.0)
        udp dport 68 accept
        # ICMP/ping + PMTUD from LAN
        ip saddr @private_v4 meta l4proto icmp accept
        # IPv6 neighbor discovery is protocol-required
        meta l4proto ipv6-icmp accept
        # ssh (8631) + Sunshine control/RTSP from LAN
        ip saddr @private_v4 tcp dport { 8631, 47984, 47989, 47990, 48010 } accept
        # Sunshine streaming + avahi mDNS from LAN
        ip saddr @private_v4 udp dport { 47998-48002, 48010, 5353 } accept
        # mDNS over IPv6 link-local (service discovery)
        ip6 saddr fe80::/10 udp dport 5353 accept
    }
    chain forward {
        type filter hook forward priority filter; policy drop;
    }
    chain output {
        type filter hook output priority filter; policy accept;
    }
}
EOF
)
# pacman compares backup files to the installed package's original checksum.
# Preserve even a locally edited copy of our template, and never flush other
# runtime policy (for example, a firewall managed by a different service).
stock_nft_config() {
  LC_ALL=C pacman -Qii nftables | awk -v path="$NFT_CONF" '
    $1 == "UNMODIFIED" && $2 == path {stock=1}
    NF >= 2 && $(NF-1) == path && $NF == "[unmodified]" {stock=1}
    END {exit !stock}'
}
if [[ -L $NFT_CONF || ( -e $NFT_CONF && ! -f $NFT_CONF ) ]]; then
  warn "Not replacing non-regular $NFT_CONF — review firewall policy manually"
elif [[ -f $NFT_CONF && $(< "$NFT_CONF") != "$NFT_RULES" ]] && ! stock_nft_config; then
  warn "$NFT_CONF is not verified stock or kit policy — leaving firewall untouched"
elif ! LIVE_RULES=$(nft list ruleset); then
  die "Cannot inspect the current nftables ruleset — firewall untouched"
elif [[ -n $LIVE_RULES ]]; then
  if [[ -f $NFT_CONF && $(< "$NFT_CONF") == "$NFT_RULES" ]] && systemctl is-active --quiet nftables.service; then
    systemctl enable nftables.service
    echo "  Kit configuration present; keeping active rules. Check enforcement with verify-install.sh."
  else
    warn "Existing live nftables rules — not flushing them or replacing $NFT_CONF"
  fi
else
  nft -c -f - <<< "$NFT_RULES" || die "Kit nftables rules failed validation — firewall untouched"
  printf '%s\n' "$NFT_RULES" > "$NFT_CONF"
  nft -f "$NFT_CONF"
  systemctl enable --now nftables.service
  echo "  nftables active: inbound LAN-only (8631/tcp, Sunshine, avahi). Verify from another host before closing this session."
fi

step "sway config: symlink config + scripts → ~/.config/sway"
# Symlinks, not copies: edits in the repo apply live, and local edits are
# easy to see/commit. Back up any pre-existing regular files first.
SWAY_DIR="/home/$TARGET_USER/.config/sway"
# install -d only assigns the requested owner to the final component. Make
# every parent writable by the target user *before* enabling any user units.
USYS="/home/$TARGET_USER/.config/systemd/user"
install -d -o "$TARGET_USER" -g "$TARGET_USER" "/home/$TARGET_USER/.config" "${USYS%/*}" "$USYS"
install -d -o "$TARGET_USER" -g "$TARGET_USER" "$SWAY_DIR/scripts"
# The config itself plus EVERY script shipped in arch/sway/scripts — the glob
# keeps this in sync with the directory, so a new script needs only its sway
# `exec` line (a stale list here used to make it fail silently at exec time);
# a non-file (e.g. __pycache__) is skipped.
SWAY_SRC="/home/$TARGET_USER/dot-files/arch/sway"
for src in "$SWAY_SRC/config" "$SWAY_SRC/scripts/"*; do
  rel="${src#"$SWAY_SRC"/}"
  [[ -f $src ]] || continue
  dst="$SWAY_DIR/$rel"
  link_managed "$src" "$dst"
done
# Waybar config ships in the main dot-files installer (link_config_dirs) —
# link_managed re-points it here if the installer never ran or left it a
# regular file/dir.
WAYBAR_DST="/home/$TARGET_USER/.config/waybar"
link_managed "/home/$TARGET_USER/dot-files/.config/waybar" "$WAYBAR_DST"

step "foot terminal config (14pt — foot's 8pt default is tiny at 4K)"
install -d -o "$TARGET_USER" -g "$TARGET_USER" "/home/$TARGET_USER/.config/foot"
FOOT_DST="/home/$TARGET_USER/.config/foot/foot.ini"
link_managed "/home/$TARGET_USER/dot-files/arch/sway/foot.ini" "$FOOT_DST"

step "wallust palette theming config (waylust — sway borders, waybar accents, foot colors)"
WALLUST_SRC="/home/$TARGET_USER/dot-files/arch/wallust"
WALLUST_DST="/home/$TARGET_USER/.config/wallust"
link_managed "$WALLUST_SRC" "$WALLUST_DST"

# AUR packages via paru. makepkg refuses to run as root, so the helper is
# built as $TARGET_USER and installed with pacman as root (no password
# prompts). Firefox covers the browser if this step fails.
if [[ -s packages/aur.txt ]]; then
  step "AUR helper (paru) + packages/aur.txt"
  BUILD=$(mktemp -d); chown "$TARGET_USER":"$TARGET_USER" "$BUILD"
  # paru is a Rust build — minutes of cargo output — so only build it when
  # missing, and never silence it: a silent makepkg looks hung and hides
  # failures. Progress streams here; only the final pacman -U is quiet.
  # [0-9]* anchors below: without one, a built paru-debug-*.pkg.tar.zst in
  # the same directory is swept up and installed alongside (SUGGESTIONS #26)
  if pacman -Q paru >/dev/null 2>&1 \
     || { sudo -u "$TARGET_USER" git clone -q --depth 1 https://aur.archlinux.org/paru.git "$BUILD/paru" \
          && sudo -u "$TARGET_USER" bash -c "cd '$BUILD/paru' && makepkg -f --noconfirm" \
          && pacman -U --noconfirm "$BUILD"/paru/paru-[0-9]*.pkg.tar.zst; }; then
    # paru -S cannot be used from a script: it shells out to `sudo pacman`
    # as $TARGET_USER, which prompts for a password root can't answer
    # (root's credentials don't carry through `sudo -u`). And `paru -S -`
    # feeds # comment lines to pacman as package targets, aborting the
    # batch. Instead: clone from AUR, import any PGP signing keys, install
    # repo deps as root, recurse into AUR deps (makepkg never needs sudo),
    # makepkg as $TARGET_USER, pacman -U as root — that logic lives in
    # arch/aur-build.sh, sourced here. KIT_DIR first (matches the running
    # script), then the just-pulled checkout for piped invocations.
    AUR_LIB="$KIT_DIR/aur-build.sh"
    [[ -s $AUR_LIB ]] || AUR_LIB="arch/aur-build.sh"
    [[ -s $AUR_LIB ]] || die "arch/aur-build.sh not found — git pull the checkout and re-run"
    # shellcheck source=aur-build.sh
    source "$AUR_LIB"
    while IFS= read -r pkg; do
      pkg="${pkg%%#*}"; pkg="${pkg//[[:space:]]/}" # strip comments/whitespace
      [[ -z $pkg ]] && continue
      build_aur "$pkg" 0 || true
    done < packages/aur.txt
    pacman -Q 1password >/dev/null 2>&1 \
      && echo "  1password installed" || warn "1password not installed — see AUR output above"
  else
    warn "paru build failed — AUR packages skipped (firefox is the browser)"
  fi
  rm -rf "$BUILD"
else
  warn "packages/aur.txt missing or empty — AUR packages skipped"
fi

step "Sunshine (Moonlight stream host, pinned ${SUNSHINE_VER}) — Mac remote desktop"
# Installed version decides: exact pin = no-op; any other installed version =
# warn (a re-run must never silently downgrade a manual upgrade, nor blind-
# upgrade over one — bump SUNSHINE_VER + SUNSHINE_SHA256 to re-pin).
if pacman -Q sunshine >/dev/null 2>&1; then
  installed_ver="$(pacman -Q sunshine | awk '{print $2}')"
  if [[ $installed_ver == "${SUNSHINE_VER}-1" ]]; then
    echo "  Sunshine ${SUNSHINE_VER}-1 already installed."
  else
    warn "Sunshine $installed_ver is installed, but this kit pins ${SUNSHINE_VER}-1 — not touching it."
    warn "If $installed_ver is an intentional upgrade, bump SUNSHINE_VER and SUNSHINE_SHA256 in arch/post-install.sh (recompute the hash from the downloaded release asset, never the URL)."
  fi
else
  fetch_pinned_asset Sunshine "$SUNSHINE_VER" "$SUNSHINE_SHA256" "$SUNSHINE_URL"
  pacman -U --noconfirm "$PINNED_ASSET"
  rm -rf "$PINNED_ASSET_DIR"
  echo "  Installed Sunshine ${SUNSHINE_VER}-1."
fi
# The upstream package sets caps as =p (permitted only), which Sunshine cannot
# raise at runtime (raising needs CAP_SETCAP, which it doesn't have) — so KMS
# capture fails and it falls back to Wayland screencopy. Make them effective
# at exec, and re-apply after pacman upgrades via a hook.
setcap cap_sys_admin,cap_sys_nice+ep /usr/bin/sunshine \
  || warn "setcap failed — Sunshine falls back to screencopy capture"
# hooks/ isn't guaranteed to exist on a fresh install (pacman creates it only
# when shipping its own hook).
mkdir -p /etc/pacman.d/hooks
cat > /etc/pacman.d/hooks/sunshine-caps.hook <<'EOF'
[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = sunshine

[Action]
Description = Restoring file capabilities for Sunshine (KMS capture)
When = PostTransaction
Exec = /usr/bin/setcap cap_sys_admin,cap_sys_nice+ep /usr/bin/sunshine
EOF
# avahi gives Moonlight mDNS auto-discovery; direct-IP connect works without it.
systemctl enable --now avahi-daemon.service 2>/dev/null \
  || warn "avahi-daemon not enabled — Moonlight discovery off (connect by IP instead)"
# video group is required for KMS capture on Wayland; applies at next login.
usermod -aG video "$TARGET_USER" 2>/dev/null \
  || warn "could not add $TARGET_USER to the video group — KMS capture will fail"
# Autostart with the session (sway config starts graphical-session.target and
# imports WAYLAND_DISPLAY for it — without that the unit runs display-less).
# Prefer the actual packaged unit. The alias may not exist until first enable;
# `show -p Id` can return the name of a *missing* unit.
SUNSHINE_UNIT=app-dev.lizardbyte.app.Sunshine.service
if [[ ! -f /usr/lib/systemd/user/$SUNSHINE_UNIT && -f /usr/lib/systemd/user/sunshine.service ]]; then
  SUNSHINE_UNIT=sunshine.service
fi
enable_user_unit "$SUNSHINE_UNIT"

step "PipeWire user units (socket activation + session policy)"
enable_user_unit pipewire.socket pipewire-pulse.socket wireplumber.service p11-kit-server.socket
# BT audio A2DP-only drop-in: pins bluez5.roles so HSP/HFP (headset) profiles
# are never created and no app can drop a BT headset to mic quality. Applies
# on wireplumber restart / next login.
WP_DROPIN_DIR="/home/$TARGET_USER/.config/wireplumber/wireplumber.conf.d"
install -d -o "$TARGET_USER" -g "$TARGET_USER" "$WP_DROPIN_DIR"
WP_DROPIN="$WP_DROPIN_DIR/51-bt-a2dp-only.conf"
[[ -e $WP_DROPIN && ! -L $WP_DROPIN ]] && mv "$WP_DROPIN" "$WP_DROPIN.pre-symlink"
ln -sfn "/home/$TARGET_USER/dot-files/arch/wireplumber/51-bt-a2dp-only.conf" "$WP_DROPIN"
# ghostty machine-local overrides include — a stub so the include in
# .config/ghostty/config resolves on fresh installs (fonts go here; see the
# dispatcher comment in .config/ghostty/config).
GHOSTTY_LOCAL="/home/$TARGET_USER/.local/state/ghostty/local"
install -d -o "$TARGET_USER" -g "$TARGET_USER" "$(dirname "$GHOSTTY_LOCAL")"
[[ -e $GHOSTTY_LOCAL ]] || printf '# machine-local ghostty overrides (host state — NOT in the repo)\n' > "$GHOSTTY_LOCAL"
# Global prep commands: wake the display when a Moonlight client connects;
# lock the session when it disconnects (the Mod+Shift+L path — start-force
# shows the swaylock sign-in view immediately and no-ops when swaylock is
# already up). Runs with the session env from the user unit.
# All logic lives in bin/arch/sunshine-prep (available via ~/bin/arch): Sunshine
# execs prep commands WITHOUT a shell, so inline "cmd || true" breaks (the
# operators reach the program as arguments), and ANY nonzero exit aborts
# the stream launch ("failed to start application") — hence a wrapper that
# always exits 0.
SUNSHINE_CONF="/home/$TARGET_USER/.config/sunshine/sunshine.conf"
if [[ -f $SUNSHINE_CONF ]]; then
  if grep -q "^global_prep_cmd.*\"/home/$TARGET_USER/bin/sunshine-prep " "$SUNSHINE_CONF"; then
    # Preserve custom prep commands and symlink-managed Sunshine configs.
    sed -i --follow-symlinks "/^global_prep_cmd/s|\"/home/$TARGET_USER/bin/sunshine-prep |\"/home/$TARGET_USER/bin/arch/sunshine-prep |g" "$SUNSHINE_CONF"
  elif ! grep -q '^global_prep_cmd' "$SUNSHINE_CONF"; then
    cat >> "$SUNSHINE_CONF" <<EOF
global_prep_cmd = [{"name":"Moonlight session","do":"/home/$TARGET_USER/bin/arch/sunshine-prep connect","undo":"/home/$TARGET_USER/bin/arch/sunshine-prep disconnect","elevated":false}]
EOF
  fi
fi

step "ChatGPT desktop app (Codex GUI) — official OpenAI pacman repo"
# OpenAI supports Arch directly (learn.chatgpt.com/docs/linux/linux-app). Its
# installer verifies the repo signing-key fingerprint against a pinned value,
# adds /etc/pacman.d/openai-chatgpt.conf (SigLevel = Required), and installs
# chatgpt-bin from the signed repo (a full pacman -Syu with normal prompts).
# Updates flow through plain `pacman -Syu` afterwards — no AUR, no builds.
if pacman -Q chatgpt-bin >/dev/null 2>&1; then
  echo "  chatgpt-bin $(pacman -Q chatgpt-bin | awk '{print $2}') — updates come with pacman -Syu"
else
  # The installer bootstraps the signed OpenAI pacman repo (its key
  # fingerprint is checked inside). It still runs as ROOT, so hash-pin it:
  # on mismatch, warn instead of executing whatever the CDN serves. Re-pin
  # deliberately after reviewing a changed upstream script.
  AI_INSTALLER_SHA256=0118dced6b62a378d590d7f93a426c9658bb56ac2611faa947f4e953297c14fa # 2026-12-30
  AI_INSTALLER=$(mktemp)
  if curl --proto '=https' --tlsv1.2 -fsL -o "$AI_INSTALLER" \
    https://persistent.oaistatic.com/codex-app-prod/linux/install-arch.sh \
    && [[ $(sha256sum "$AI_INSTALLER" | awk '{print $1}') == "$AI_INSTALLER_SHA256" ]]; then
    bash "$AI_INSTALLER" \
      || warn "OpenAI installer failed — download it and run 'sudo bash install-arch.sh' manually"
  else
    warn "OpenAI installer missing or hash-mismatched — install manually per learn.chatgpt.com/docs/linux/linux-app, then update AI_INSTALLER_SHA256 in post-install.sh"
  fi
  rm -f "$AI_INSTALLER"
fi

step "AI coding CLIs — official user-level installers (grok, agy)"
# Grok (xAI) and Antigravity (Google) ship curl|bash installers that run as
# the target user, no root and no pacman/npm package: grok -> ~/.grok/bin,
# agy -> ~/.local/bin. Both installers sha512-verify their downloads against
# their own release manifests; updates are handled by the tools themselves
# (`grok update`, re-run the agy installer). opencode is NOT here: it ships
# as a proper npm package (@opencode/cli) and is a pinned seed in
# bun-globals.txt instead — the registry names agy/antigravity are
# placeholders, not Google's CLI.
if [[ -x /home/$TARGET_USER/.grok/bin/grok ]]; then
  echo "  grok already installed — updates come from 'grok update'"
else
  sudo -u "$TARGET_USER" bash -c 'curl -fsSL https://x.ai/cli/install.sh | bash' \
    || warn "grok installer failed — run as user: curl -fsSL https://x.ai/cli/install.sh | bash"
fi
if [[ -x /home/$TARGET_USER/.local/bin/agy ]]; then
  echo "  agy already installed — updates come from re-running its installer"
else
  sudo -u "$TARGET_USER" bash -c 'curl -fsSL https://antigravity.google/cli/install.sh | bash' \
    || warn "agy installer failed — run as user: curl -fsSL https://antigravity.google/cli/install.sh | bash"
fi

step "Plexamp (Plex music client) — x64 AppImage, user-space (self-updating)"
# Installed USER-SPACE (~/.local/plexamp) on purpose: the Tauri in-app
# updater updates by replacing the AppImage file in place, which needs
# write access — the old root-owned /opt/plexamp made the app's own
# "Update now" button a silent no-op. The PLEXAMP_VER/SHA256 constants
# are the FIRST-INSTALL SEED only (hash-verified download so fresh
# installs are reproducible); after seeding, the app owns its updates
# and may run ahead of the pin by design. bin/arch/pinned-update does
# NOT cover Plexamp — it is Sunshine-only.
plexamp_home="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
plexamp_dir="$plexamp_home/.local/plexamp"
plexamp_grp="$(id -gn "$TARGET_USER")"
if [[ ! -f $plexamp_dir/Plexamp.AppImage ]]; then
  fetch_pinned_asset Plexamp "$PLEXAMP_VER" "$PLEXAMP_SHA256" "$PLEXAMP_URL"
  chmod +x "$PINNED_ASSET"
  sudo -u "$TARGET_USER" mkdir -p "$plexamp_dir" \
    "$plexamp_home/.local/share/applications" \
    "$plexamp_home/.local/share/icons/hicolor"
  install -m 755 -o "$TARGET_USER" -g "$plexamp_grp" \
    "$PINNED_ASSET" "$plexamp_dir/Plexamp.AppImage"
  # Desktop entry + icons live inside the image; --appimage-extract needs no
  # fuse2 (it extracts to ./squashfs-root in the CWD — anchored in the
  # private temp dir, never a predictable /tmp path).
  # Exec line mirrors the proven AUR plexamp-appimage recipe — keep the
  # sandbox flag: the FUSE mount location breaks Electron's seccomp filter.
  (cd "$PINNED_ASSET_DIR" && "./$(basename "$PINNED_ASSET")" --appimage-extract >/dev/null)
  for res in 32x32 128x128 256x256@2; do
    install -D -m 644 -o "$TARGET_USER" -g "$plexamp_grp" \
      "$PINNED_ASSET_DIR/squashfs-root/usr/share/icons/hicolor/$res/apps/Plexamp.png" \
      "$plexamp_home/.local/share/icons/hicolor/$res/apps/Plexamp.png"
  done
  cat > "$PINNED_ASSET_DIR/Plexamp.desktop" <<EOF
[Desktop Entry]
Categories=AudioVideo;Audio;Music;
Comment=Beautiful music player for Plex
Exec=env APPIMAGELAUNCHER_DISABLE=1 DESKTOPINTEGRATION=0 LD_PRELOAD=/usr/lib/libwayland-client.so ${plexamp_dir}/Plexamp.AppImage --disable-seccomp-filter-sandbox
StartupWMClass=tv.plex.plexamp
Icon=Plexamp
Name=Plexamp
Terminal=false
Type=Application
MimeType=x-scheme-handler/plex
EOF
  install -m 644 -o "$TARGET_USER" -g "$plexamp_grp" \
    "$PINNED_ASSET_DIR/Plexamp.desktop" \
    "$plexamp_home/.local/share/applications/Plexamp.desktop"
  rm -rf "$PINNED_ASSET_DIR"
  echo "  Seeded Plexamp ${PLEXAMP_VER} to ${plexamp_dir} — updates via the app's own 'Update now'."
else
  echo "  Plexamp already installed at ${plexamp_dir} — updates are the app's own."
fi
# 2026-12 migration: the pre-user-space kit install lived root-owned in
# /opt/plexamp (plus a system desktop entry + icons) that the in-app
# updater could never replace. Clean the legacy copies up unconditionally —
# rm -f on the entry/icons is a no-op on machines that never had them.
if [[ -d /opt/plexamp ]]; then
  rm -rf /opt/plexamp
  echo "  Removed legacy root-owned /opt/plexamp install."
fi
rm -f /usr/share/applications/Plexamp.desktop
rm -f /usr/share/icons/hicolor/{32x32,128x128,256x256@2}/apps/Plexamp.png
command -v update-desktop-database >/dev/null \
  && update-desktop-database /usr/share/applications || true
pacman -Q fuse2 >/dev/null 2>&1 \
  || warn "fuse2 not installed — Plexamp won't launch (it is in packages/pacman.txt)"

step "YubiKey sudo (pam_u2f) — guided, skip with Enter"
# Packages (libfido2/pam-u2f/yubikey-manager) came with the pacman batch.
# Everything here needs the key PLUGGED IN and a fingerprint prompt
# answered, so it is opt-in — nothing on this machine changes unless the
# answer is y. Re-runs are no-ops once /etc/pam.d/sudo has pam_u2f.
# Full notes (both platforms): ~/dot-files/YUBIKEY.md
YK_HOST="$(cut -d. -f1 /etc/hostname)"
PAM_SUDO=/etc/pam.d/sudo
PAM_SDDM=/etc/pam.d/sddm
ykline() {
  printf 'auth       sufficient   pam_u2f.so cue userverification=required origin=pam://%s appid=pam://%s [cue_prompt=%s]' \
    "$YK_HOST" "$YK_HOST" "$1"
}
if ! command -v ykman >/dev/null 2>&1; then
  warn "ykman missing — YubiKey setup skipped (YUBIKEY.md covers manual setup)"
elif ! ykman fido info >/dev/null 2>&1; then
  warn "no YubiKey detected — fingerprint-sudo left OFF (plug in + re-run, or YUBIKEY.md)"
else
  read -r -p "YubiKey detected — fingerprint-sudo for $TARGET_USER? [y/N] " yk_answer
  if [[ ${yk_answer:-} =~ ^[Yy]$ ]]; then
    AUTHFILE="/home/$TARGET_USER/.config/Yubico/u2f_keys"
    if [[ ! -s $AUTHFILE ]]; then
      sudo -u "$TARGET_USER" mkdir -p "/home/$TARGET_USER/.config/Yubico"
      echo "  Touch + scan your fingerprint when the key blinks (timeout = just re-run):"
      if sudo -u "$TARGET_USER" env HOME="/home/$TARGET_USER" pamu2fcfg -V \
        -o "pam://$YK_HOST" -i "pam://$YK_HOST" \
        | sudo -u "$TARGET_USER" tee "$AUTHFILE" >/dev/null; then
        echo "  Key registered for $TARGET_USER."
      else
        warn "key registration failed — PAM untouched (re-run and complete the scan)"
        rm -f "$AUTHFILE"
      fi
    else
      echo "  Key already registered for $TARGET_USER ($AUTHFILE)."
    fi
    if [[ -s $AUTHFILE ]] && ! grep -q pam_u2f.so "$PAM_SUDO"; then
      # 3-attempt stack: each line is one fingerprint window; the trailing
      # "include system-auth" is the password fallback (remote sudo needs it).
      # The pam_exec gate line above the u2f lines skips fingerprinting for
      # SSH sessions (pam_u2f has no remote-session awareness of its own):
      # fido2-local-check exits 0 when an sshd ancestor is FOUND (remote ->
      # PAM_SUCCESS -> [success=3] skips the u2f lines, so sudo falls
      # straight through to the password) and 1 for local sessions (module
      # error -> "default=ignore" -> the u2f lines run). If the script is
      # ever missing, pam_exec errors and "default=ignore" degrades to the
      # plain fingerprint stack. success=3 MUST equal the number of u2f
      # lines. OpenSSH >= 9.8 connection processes are comm "sshd-session";
      # the script matches both names while walking to PPid 1.
      [[ -f "$KIT_DIR/fido2-local-check" ]] || KIT_DIR="/home/$TARGET_USER/dot-files/arch"
      install -m 755 "$KIT_DIR/fido2-local-check" /usr/local/sbin/fido2-local-check
      cp -f -- "$PAM_SUDO" "$PAM_SUDO.yubikey.bak"
      { printf 'auth       [success=3 default=ignore] pam_exec.so quiet /usr/local/sbin/fido2-local-check\n'
        ykline "Scan your finger — attempt 1 of 3"; echo
        ykline "Try again — attempt 2 of 3"; echo
        ykline "Last chance — attempt 3 of 3"; echo
        cat -- "$PAM_SUDO.yubikey.bak"; } > "$PAM_SUDO"
      chmod 644 -- "$PAM_SUDO"
      echo "  sudo accepts fingerprint (3 attempts) with password fallback;"
      echo "  SSH sessions skip the fingerprint window (pam_exec gate)."
      echo "  TEST in a NEW terminal before closing this one: sudo -k && sudo true"
    elif grep -q pam_u2f.so "$PAM_SUDO"; then
      echo "  /etc/pam.d/sudo already has pam_u2f — leaving it alone."
    fi
    if [[ -s $AUTHFILE ]] && ! grep -q pam_u2f.so "$PAM_SDDM" 2>/dev/null; then
      read -r -p "Also require the key at the sddm login (password AND fingerprint)? [y/N] " yk_sddm
      if [[ ${yk_sddm:-} =~ ^[Yy]$ ]]; then
        cp -f -- "$PAM_SDDM" "$PAM_SDDM.yubikey.bak"
        sed -i '1a auth       required     pam_u2f.so nouserok cue userverification=required origin=pam://'"$YK_HOST"' appid=pam://'"$YK_HOST" "$PAM_SDDM"
        echo "  sddm login now needs password AND fingerprint (nouserok = only users with an authfile)."
      fi
    fi
  else
    echo "  skipped — see YUBIKEY.md for the manual path"
  fi
fi

step "Display manager (sddm) — installs with the desktop batch, enable now"
systemctl enable sddm.service 2>/dev/null \
  || warn "sddm not enabled — check: systemctl enable sddm"
# sddm login background: tile the current wallpaper into a custom theme.
# Needs a generated wallpaper first (generate-wallpapers runs on first login);
# re-run by hand after changing the wallpaper: sudo ~/.config/sway/scripts/update-sddm-background
if [[ -x /home/$TARGET_USER/dot-files/arch/sway/scripts/update-sddm-background ]]; then
  /home/$TARGET_USER/dot-files/arch/sway/scripts/update-sddm-background \
    || warn "sddm background not set (no wallpaper yet?) — run update-sddm-background after generate-wallpapers"
fi

step "Bluetooth: enable the service when an adapter is present"
if pacman -Q bluez >/dev/null 2>&1 && ls /sys/class/bluetooth/hci* >/dev/null 2>&1; then
  rfkill unblock bluetooth 2>/dev/null || true
  enable_system_unit bluetooth.service
else
  echo "  No Bluetooth adapter detected — service left off"
fi

step "Wi-Fi: radio off by default (opt-in via the waybar wifi module)"
# The motherboard Wi-Fi comes up with NetworkManager managing it and — with
# any saved profile — auto-joining at boot. This desktop treats Wi-Fi as
# opt-in: NM persists the radio state, so one `off` here (idempotent on
# re-runs) keeps it dark until the waybar wifi module (bin/arch/waybar-wifi,
# click → enable + pick a network) turns it on. Ethernet is unaffected.
if ls /sys/class/net/wl* >/dev/null 2>&1; then
  nmcli radio wifi off 2>/dev/null \
    || warn "could not set the Wi-Fi radio off — run: nmcli radio wifi off"
  echo "  Wi-Fi radio off (networks stay one click away in waybar)"
else
  echo "  No Wi-Fi device detected — skipped"
fi

step "Ethernet: Wake-on-LAN (magic packet) on every wired connection"
# Remote wake-from-off: the BIOS toggles are the user's (Gigabyte B550
# Vision D-P: Settings → Platform Power → Wake on LAN Enabled, ErP
# Disabled, Restore AC Power Loss → Power On) — the OS cannot read or set
# those. What the OS owns is the driver flag: NM re-applies wake-on-lan
# `magic` at every connect, so suspend, shutdown and a power cycle all
# leave the NIC armed (`sudo ethtool <iface>` shows `Wake-on: g`). The
# default (`wake-on-lan: default`) leaves the driver whatever the BIOS
# last left it — not durable.
while IFS= read -r con; do
  nmcli connection modify "$con" 802-3-ethernet.wake-on-lan magic \
    || warn "could not set wake-on-lan on connection '$con'"
  dev=$(nmcli -t -f NAME,DEVICE connection show --active 2>/dev/null \
    | awk -F: -v c="$con" '$1 == c { print $4 }')
  [ -n "$dev" ] && nmcli device reapply "$dev" >/dev/null 2>&1
done < <(nmcli -t -f NAME,TYPE connection 2>/dev/null \
  | awk -F: '$2 == "802-3-ethernet" { print $1 }')

step "fwupd: firmware update metadata refresh (NVMe/GPU/motherboard)"
if pacman -Q fwupd >/dev/null 2>&1; then
  rc=0
  fwupdmgr refresh || rc=$?
  # rc 2 = FWUPD_EXIT_NOTHING_TO_DO: metadata already current (re-runs, or the
  # fwupd-refresh.timer beat us) — success, not a failure.
  [[ $rc -eq 0 || $rc -eq 2 ]] \
    || warn "fwupdmgr refresh failed (rc=$rc) — run it by hand once networking is up"
else
  warn "fwupd not installed — firmware updates stay manual"
fi

step "Update nudges: weekly checkupdates+paru check + notify-send (user systemd timer)"
# Arch never auto-updates; this only makes pending upgrades visible. The
# script/units live in the repo and are symlinked (edits apply live).
for f in check-updates check-updates-notify check-updates.service check-updates.timer \
  vim-pin-check vim-pin-check.service vim-pin-check.timer \
  mem-watch-notify mem-watch.service mem-watch.timer \
  sway-session.target sway-session-save.service sway-session-save.timer \
  waybar-alerts.service yk-pin-watch.service ssh-agent.service llama-router.service \
  hermes-proxy.service acme-renew.service acme-renew.timer bt-audio-switch.service \
  dependabot-janitor.service dependabot-janitor.timer; do
  dst="$USYS/$f"
  link_managed "/home/$TARGET_USER/dot-files/arch/systemd/user/$f" "$dst"
done
# ssh-agent's socket path is exported to every user unit via environment.d
UENVDIR="/home/$TARGET_USER/.config/environment.d"
install -d -o "$TARGET_USER" -g "$TARGET_USER" "$UENVDIR"
UENVDST="$UENVDIR/ssh-agent-sock.conf"
link_managed "/home/$TARGET_USER/dot-files/arch/systemd/user/ssh-agent-sock.conf" "$UENVDST"
if pacman -Q pacman-contrib >/dev/null 2>&1; then
  enable_user_unit check-updates.timer mem-watch.timer waybar-alerts.service yk-pin-watch.service ssh-agent.service
else
  warn "pacman-contrib missing — install it, then: systemctl --user enable --now check-updates.timer mem-watch.timer waybar-alerts.service yk-pin-watch.service ssh-agent.service"
fi
# bt-audio-switch: default output follows Bluetooth headphones on/off and
# returns to the last-wired sink. Needs only pipewire-pulse (socket-activated
# on first use) — no pacman-contrib gate.
enable_user_unit bt-audio-switch.service
# vim-pin-check: monthly "upstream moved" nudge for the pinned vim plugins.
# Needs only git + notify-send — no pacman-contrib gate.
enable_user_unit vim-pin-check.timer

# dependabot-janitor: daily squash-merge of trivial dependabot PRs, mako
# notification for the rest. Needs only gh + notify-send — no gate.
enable_user_unit dependabot-janitor.timer

# Periodic sway window snapshot (session restore across reboots). Only
# meaningful inside a sway session: the timer is bound to sway-session.target
# and the save needs SWAYSOCK from the imported session environment.
if [[ -f "/home/$TARGET_USER/.config/sway/config" ]]; then
  enable_user_unit sway-session-save.timer
else
  warn "no sway session config found — enable later: systemctl --user enable --now sway-session-save.timer"
fi

# hermes-proxy: opt-in OpenAI proxy for pi/opencode against the Nous Portal.
# Gated on the hermes launcher AND a free port — an ad-hoc `hermes proxy
# start` holding 8645 makes the unit crash-loop on 'address already in use'.
if ss -tln 2>/dev/null | grep ':8645 ' >/dev/null; then
  warn "port 8645 already bound — stop the ad-hoc 'hermes proxy start' first, then: systemctl --user enable --now hermes-proxy.service"
elif [[ -x /home/$TARGET_USER/.hermes/hermes-agent/.hermes/bin/hermes ]]; then
  enable_user_unit hermes-proxy.service
fi

# acme-renew: only meaningful where ~/.acme.sh exists (certs for OTHER
# machines — e.g. the NAS — are minted from this host; the acme.sh account
# state is host-local and part of the private-config backup). The timer is
# the actual scheduler; acme.sh --cron renews only what is due.
if [[ -x /home/$TARGET_USER/.acme.sh/acme.sh ]]; then
  enable_user_unit acme-renew.timer
fi

step "Silence TDX probe warning (AMD/VMs have no Intel TDX; the module logs an error every boot)"
printf 'blacklist tdx-host\n' > /etc/modprobe.d/blacklist-tdx-host.conf

step "Disable amdgpu runtime PM (DPMS-off + VRR wake leaves corrupted scanout on RX 7900)"
# With the display off the GPU runtime-suspends; the next wake is a full device
# resume racing the VRR re-enable (amdgpu_dm_handle_vrr_transition WARNING) and
# can leave torn/mirrored scanout garbage. Keep the GPU awake instead; wake is
# then a light atomic commit. Cost: a few watts while the monitor is off.
# Requires initramfs rebuild to apply (amdgpu loads via the kms hook).
# Add-if-absent + skip the rebuild when already configured: this file may
# carry other hand-set options (don't clobber them), and a re-run must not
# pay a full initramfs rebuild for a no-op.
if grep -qs '^options amdgpu runpm=0$' /etc/modprobe.d/amdgpu-runpm.conf; then
  echo "  runpm=0 already set — skipping write and initramfs rebuild"
else
  printf 'options amdgpu runpm=0\n' >> /etc/modprobe.d/amdgpu-runpm.conf
  mkinitcpio -P
fi

step "System tuning (Ryzen 5900X / desktop workstation)"
# -- makepkg: use all threads for builds and native march --
if grep -q '^#MAKEFLAGS=' /etc/makepkg.conf; then
  sed -i 's/^#MAKEFLAGS=.*/MAKEFLAGS="-j$(nproc)"/' /etc/makepkg.conf
fi
# Native CPU optimisation for locally-compiled packages (AUR etc.)
if grep -q '^\(CFLAGS=.*\)-march=x86-64 -mtune=generic' /etc/makepkg.conf; then
  sed -i 's/-march=x86-64 -mtune=generic/-march=native -mtune=native/' /etc/makepkg.conf
fi
# Use all cores for ZSTD package compression (already default for -T0 but explicit)
if grep -q '^COMPRESSZST=.*-T0' /etc/makepkg.conf; then
  :  # already parallel
elif grep -q '^COMPRESSZST=' /etc/makepkg.conf; then
  sed -i "s/^COMPRESSZST=.*/COMPRESSZST=(zstd -c -T0 -)/" /etc/makepkg.conf
fi

# -- CPU governor: performance for desktop (not laptop) --
cat > /etc/tmpfiles.d/cpu-governor.conf <<'EOF'
# Set all CPU cores to performance governor at boot
w /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor - - - - performance
EOF
# Also apply right now
for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
  echo performance > "$g" 2>/dev/null || true
done

# -- amd_pstate EPP: prefer performance on desktop --
cat > /etc/tmpfiles.d/amd-pstate-epp.conf <<'EOF'
w /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference - - - - performance
EOF
for e in /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference; do
  echo performance > "$e" 2>/dev/null || true
done

# -- I/O scheduler: none for NVMe (already direct to hardware) --
for sched in /sys/block/nvme*/queue/scheduler; do
  echo none > "$sched" 2>/dev/null || true
done
cat > /etc/udev/rules.d/60-io-scheduler.rules <<'EOF'
# NVMe: no scheduler (hardware handles queuing)
ACTION=="add|change", KERNEL=="nvme*", ATTR{queue/scheduler}="none"
# SATA/USB: mq-deadline
ACTION=="add|change", KERNEL=="sd*", ATTR{queue/scheduler}="mq-deadline"
EOF

# -- VM tuning for 64GB RAM desktop --
cat > /etc/sysctl.d/99-desktop-tuning.conf <<'EOF'
# Lower swappiness — plenty of RAM, prefer keeping things in memory
vm.swappiness = 10
# Reduce vfs_cache_pressure — keep dentries/inodes cached longer
vm.vfs_cache_pressure = 50
# Larger dirty page ratio — NVMe can handle big flushes
vm.dirty_ratio = 30
vm.dirty_background_ratio = 10
# Increase inotify watches for large projects (IDEs, file watchers)
fs.inotify.max_user_watches = 524288
fs.inotify.max_user_instances = 1024
# Multi-homed host (2 wired + wifi): an interface answers ARP only for
# addresses it actually holds. Without this, a second interface on the same
# L2 answers probes for the first one's address and NM's duplicate-address
# detection declares a false conflict, tearing the interface's routes down
# (seen 2026-12-30: wifi answered for enp79s0's 10.0.0.13, default route flap)
net.ipv4.conf.all.arp_ignore = 1
net.ipv4.conf.default.arp_ignore = 1
EOF
sysctl --system > /dev/null 2>&1

step "Remove NVIDIA userspace (full-AMD build — pulled in by vulkan-driver provider choice)"
# vulkan-radeon is installed by now, so nothing depends on nvidia-utils.
pacman -Rns --noconfirm nvidia-utils lib32-nvidia-utils 2>/dev/null \
  || echo "  (nvidia stack not present — nothing to remove)"

step "Local drives: data disks → /etc/fstab (machine-local config, opt-in after setup)"
# The TOOL lives in the kit (refreshed every run — code, not configuration).
# The drive LIST is host-local (/etc/dot-files/drives.tsv, never committed):
# while absent, template generates a candidate list from the attached
# disks; once it exists this step is opt-in and re-runs leave every drive
# decision untouched. Add/replace a drive later by editing the tsv and
# re-running: sudo local-drives apply
# KIT_DIR was canonized at the top, pre-cd; fall back to the just-pulled
# checkout when the script had no usable path (piped/eval'd invocation).
[[ -f "$KIT_DIR/local-drives" ]] || KIT_DIR="/home/$TARGET_USER/dot-files/arch"
install -m 755 "$KIT_DIR/local-drives" /usr/local/sbin/local-drives
if [[ -e /etc/dot-files/drives.tsv ]]; then
  echo "  Already configured — post-install will not touch it again."
  echo "  Add/replace a drive: edit /etc/dot-files/drives.tsv, then: sudo local-drives apply"
else
  TU_UID=$(id -u "$TARGET_USER")
  TU_GID=$(id -g "$TARGET_USER")
  if /usr/local/sbin/local-drives template --uid "$TU_UID" --gid "$TU_GID"; then
    echo "  Candidate list generated. Review /etc/dot-files/drives.tsv"
    echo "  (delete the REVIEW line), then: sudo local-drives apply"
  else
    warn "could not generate the drive list — set up later with: sudo local-drives template"
  fi
fi

step "Finishing touches"
# Why this exists: archinstall and the live-ISO session run as ROOT and can
# leave root-owned files in the target user's home (e.g. fish config) — files
# the user then can't edit. It's a fresh-install-only cleanup, so gate it on
# a stamp: re-runs must not pay a full recursive walk of a large home (Steam
# library). If root-owned files ever reappear, fix by hand:
#   sudo chown -R "$TARGET_USER":"$TARGET_USER" ~
# (The ISO can't do this itself — the home only exists on the target and
# archinstall has no chown hook; post-install IS the after-install phase.)
FIRST_RUN_STAMP=/var/lib/dot-files/.post-install.stamp
if [[ -e $FIRST_RUN_STAMP ]]; then
  echo "  Ownership cleanup already done (fresh-install only) — skipping recursive chown."
else
  chown -R "$TARGET_USER":"$TARGET_USER" "/home/$TARGET_USER" || warn "chown of /home/$TARGET_USER failed"
  install -d -m 755 /var/lib/dot-files
  : > "$FIRST_RUN_STAMP"
fi
if [[ ${DOTFILES_VM_TEST:-0} == 1 ]]; then
  # A transient job has no terminal. Packages are installed above; the test
  # user has no provisioning sudo privileges and cannot answer chsh prompts.
  sudo -H -u "$TARGET_USER" env DOTFILES_CI=1 bash -c 'cd ~/dot-files && ./install' \
    || die "VM dot-files installer failed"
else
  sudo -H -u "$TARGET_USER" bash -c 'cd ~/dot-files && ./install' || warn "./install had warnings — review output above"
fi

# Dark theme by default: the XDG settings portal (org.freedesktop.appearance
# color-scheme) is what Firefox and friends read for prefers-color-scheme,
# and it is backed by dconf, which only exists in a session. dbus-run-session
# spins up a throwaway bus so this works before the user ever logs in.
# Idempotent: it always writes the same values.
step "Setting dark theme defaults (GTK + portal color-scheme)"
sudo -u "$TARGET_USER" env HOME="/home/$TARGET_USER" \
  dbus-run-session -- bash -c \
  "gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' && \
   gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita-dark'" \
  || warn "could not set gsettings dark theme (portal/gtk-theme)"

step "Firefox: restore previous session by default (system policy)"
# Firefox's own crash-proof session store reopens every window and tab after
# a reboot/relogin. The policy (not a per-profile pref) applies to all
# profiles, survives profile resets, and is what bin/arch/sway-session
# restore relies on for browsers (it launches Firefox once and lets the
# browser reopen its own windows).
install -d /etc/firefox/policies
cat > /etc/firefox/policies/policies.json <<'EOF'
{
  "policies": {
    "Homepage": { "StartPage": "previous-session" }
  }
}
EOF

step "Hibernation: swapfile + resume wiring (btrfs + systemd-boot; idempotent)"
# Full script: bin/arch/hibernate-setup — swapfile subvol, fstab, mkinitcpio
# resume hook, systemd-boot resume= params, zram sleep hook. It never
# hibernates itself; testing is manual: sudo systemctl hibernate
if [[ -x "$KIT_DIR/../bin/arch/hibernate-setup" ]]; then
  "$KIT_DIR/../bin/arch/hibernate-setup" \
    || warn "hibernate-setup failed — re-run later: sudo ~/bin/arch/hibernate-setup"
else
  warn "hibernate-setup missing from the kit checkout — enable later: sudo ~/bin/arch/hibernate-setup"
fi

step "Local LLM: llama.cpp router (default local runtime — OpenAI endpoint on https://llama.marg.town:8080, native TLS via the OPNsense cert pipeline)"
# Router mode serves every GGUF listed in the preset behind ONE endpoint; only
# one model is resident at a time (LLMU eviction), which is what a single
# 20GB card needs. The preset ships in the kit and is symlinked per-user.
install -d -o "$TARGET_USER" -g "$TARGET_USER" "/home/$TARGET_USER/.config/llama.cpp"
install -d -o "$TARGET_USER" -g "$TARGET_USER" "/home/$TARGET_USER/models/llama.cpp"
LLAMAINI="/home/$TARGET_USER/.config/llama.cpp/models.ini"
link_managed "/home/$TARGET_USER/dot-files/arch/llama/models.ini" "$LLAMAINI"
# The unit itself is symlinked with the other user units further down.
if pacman -Q llama-cpp >/dev/null 2>&1; then
  enable_user_unit llama-router.service
  enable_user_unit llama-tls-reload.path
  echo "  TLS uses the llama.marg.town SERVICE alias (machine-independent). Register"
  echo "  the cert push on this host after install (needs OPNsense creds in ~/.hermes/.env):"
  echo "    TLS_NAME=llama.marg.town TLS_SFTP_PORT=8631 TLS_CERT_DIR=~/.config/llama-tls \\"
  echo "      ~/dot-files/bin/arch/opnsense-cert-register"
  echo "  GGUFs are NOT pulled (multi-GB). Download the kit's model set when you"
  echo "  configure local inference:  ~/dot-files/bin/arch/llama-pull"
  echo "  (manifest: arch/llama/models.txt, serving presets: arch/llama/models.ini)"
else
  warn "llama-cpp missing — install llama-cpp + ggml-hip, then: systemctl --user enable --now llama-router.service"
fi

step "Stock quotes (Mod+Shift+y) — finnhub key required"
# The key is a personal free-tier token; there is nothing to provision
# automatically — bin/stock-quote is finnhub-only (no browser fallback)
# and fails with a setup hint without it.
echo "  Required: sign up free at https://finnhub.io, then as your user:"
echo "  mkdir -p ~/.config/stock-quote; echo YOUR_KEY > ~/.config/stock-quote/finnhub-key"

step "Done. Next: reboot, then run ~/dot-files/arch/verify-install.sh (as your user, no sudo needed for most checks.)"
