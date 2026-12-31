#!/usr/bin/env bash
# arch/test/run-vm-test.sh — full local VM verification of the arch install kit.
#
# NEVER RUN IN CI: boots QEMU with TCG emulation, drives the unattended
# archinstall over QMP, and (with --post-install) validates post-install.sh
# over SSH. Requires an arm64/x86_64 Mac with qemu + tesseract installed.
#
# Stages:
#   run-vm-test.sh install        # fresh 40G disk, ISO install, ends after completion
#   run-vm-test.sh prep-ssh       # ISO chroot: sshd + keys + 9p share for post-install
#   run-vm-test.sh post-install   # run post-install.sh in the installed system over SSH
#   run-vm-test.sh verify         # assert post-install outcomes over SSH
#
# The VM is launched by this script if none is running; artifacts (disk,
# vars.fd, shots, keys) stay in this directory and are gitignored.
set -euo pipefail

[[ -n ${CI:-} ]] && { echo "REFUSING TO RUN: VM tests must never run in CI (GitHub Actions etc.)." >&2; exit 1; }

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$DIR/../.." && pwd)"
ISO="$(ls -t "$REPO"/arch/iso/out/*.iso 2>/dev/null | head -n1 || true)"
[[ -n "$ISO" ]] || { echo "no ISO — run ./arch/build-iso.sh first" >&2; exit 1; }

DISK="$DIR/test-disk.qcow2"
VARS="$DIR/vars.fd"
MON=/tmp/arch-vm-qmp.sock
SSH_PORT=2222
# Host side of post-install's in-guest sshd (:8631). Host 8631 is taken by
# this Mac's own sshd, so the host side maps to 18631; guest stays 8631.
SSH_PORT_POST=18631
# Guest resources: override per-run, e.g. VM_SMP=8 VM_MEM=8192 ./run-vm-test.sh install
# With KVM each vCPU is a host thread, so scale to the builder's free cores.
VM_SMP=${VM_SMP:-4}
VM_MEM=${VM_MEM:-4096}
SHARE_TAG=vmshare
SHARE_DIR="$DIR/vm-share"
KEY="$DIR/keys/test_key"

# Preflight: required files checked BEFORE any VM work, all missing reported.
# keys/test_key and keys/rootpw are generated locally (gitignored) — test_key
# is created on demand in launch_vm; rootpw must be created once by hand.
missing=()
# Portable tool + firmware detection: brew on macOS, distro packages on Linux.
if [[ -x /opt/homebrew/bin/qemu-system-x86_64 ]]; then
  QEMU=/opt/homebrew/bin/qemu-system-x86_64
  OVMF_CODE=/opt/homebrew/share/qemu/edk2-x86_64-code.fd
  OVMF_VARS_TMPL=/opt/homebrew/share/qemu/edk2-i386-vars.fd
else
  QEMU=$(command -v qemu-system-x86_64 2>/dev/null) || missing+=("qemu-system-x86_64 — brew install qemu (macOS) or pacman -S qemu-desktop (Arch)")
  # Arch's edk2-ovmf uses lowercase '.4m.fd'; Debian/OVMF uses '.4M.fd'/'.fd';
  # qemu's own firmware dir uses 'edk2-x86_64-code.fd'. Accept them all.
  # NB: [[ -f ]] tests, not `ls multi-glob | head` — under pipefail, ls exits
  # 2 when ANY pattern misses and set -e kills the script silently.
  for d in /usr/share/edk2/x64 /usr/share/OVMF /usr/share/qemu /usr/share/ovmf; do
    for f in "$d"/OVMF_CODE.4m.fd "$d"/OVMF_CODE.4M.fd "$d"/OVMF_CODE.fd "$d"/edk2-x86_64-code.fd; do
      if [[ -f $f ]]; then
        OVMF_CODE=$f
        for v in "$d"/OVMF_VARS.4m.fd "$d"/OVMF_VARS.4M.fd "$d"/OVMF_VARS.fd "$d"/edk2-i386-vars.fd; do
          [[ -f $v ]] && { OVMF_VARS_TMPL=$v; break; }
        done
        break
      fi
    done
    [[ -n ${OVMF_CODE:-} ]] && break
  done
  [[ -n ${OVMF_CODE:-} ]] || missing+=("edk2/OVMF firmware — brew install qemu (macOS) or pacman -S edk2-ovmf (Arch)")
fi
case "${1:-}" in
  install) ;;
  *) [[ -f "$DISK" ]] || missing+=("test-disk.qcow2 — run './run-vm-test.sh install' first to create it") ;;
esac
case "${1:-}" in
  install|prep-ssh|post-install)
    [[ -f "$DIR/keys/rootpw" ]] \
      || missing+=("arch/test/keys/rootpw — throwaway VM root password; create with: umask 077; printf 'vmtest123\\n' > arch/test/keys/rootpw")
    ;;
esac
if (( ${#missing[@]} )); then
  echo "error: harness preflight failed — ${#missing[@]} required file(s)/tool(s) missing:" >&2
  printf '  - %s\n' "${missing[@]}" >&2
  exit 1
fi

vm_running() { pgrep -f "qemu-system-x86_64.*$DISK" >/dev/null 2>&1; }
qmp() { (cd "$DIR" && python3 qmp.py "$@"); }
wait_screen() { (cd "$DIR" && python3 waitfor.py "$1" "${2:-600}" "${3:-15}"); }
type_keys() { qmp key "$1"; }

# autostart.sh's prompt sequence (post-caf91b6): hostname → drive inventory →
# protect list → target. Shared by every stage — each stage is a separate
# process, so these live at top level, not inside a stage function.
answer_hostname() {
  wait_screen "Hostname for the" 600 15
  qmp keyraw ret   # bare Enter accepts the random suggestion
}
answer_protect_none() {
  wait_screen "Disks to PROTECT" 120 5
  qmp keyraw ret   # Enter = protect nothing (VM disk is throwaway)
}

# Newer brew qemu dropped the edk2-i386-vars.fd template. OVMF auto-formats
# a blank varstore pflash, so synthesize one of the exact pair size
# (4194304 = 3653632-byte code + 540672-byte vars) when no template exists.
ensure_vars() {
  [[ -s $VARS ]] && return 0
  if [[ -n ${OVMF_VARS_TMPL:-} && -f $OVMF_VARS_TMPL ]]; then
    cp "$OVMF_VARS_TMPL" "$VARS"
  else
    dd if=/dev/zero of="$VARS" bs=540672 count=1 status=none
  fi
}

launch_vm() {
  vm_running && return 0
  rm -f "$VARS"
  ensure_vars
  rm -f "$MON"
  mkdir -p "$SHARE_DIR"
  # Test-only throwaway SSH key (gitignored) — never your real one.
  [[ -f "$KEY" ]] || ssh-keygen -t ed25519 -N "" -f "$KEY" -C "arch-vm-test" >/dev/null
  cp "$KEY.pub" "$SHARE_DIR/authorized_keys"
  cp "$REPO/arch/post-install.sh" "$SHARE_DIR/post-install.sh"
  cp "$DIR/setup-installed.sh" "$SHARE_DIR/setup-installed.sh"
  # VM_WITH_CD=0 boots the installed disk (no ISO attached)
  # bootindex is the only thing OVMF honors for boot order (fw_cfg bootorder
  # beats both NVRAM entries and the legacy -boot d hint). Both drives are
  # explicit -device attachments so their bootindex can be controlled:
  # prep-ssh boots the ISO (cd=1, disk=2); post-install boots the installed
  # disk (QEMU_DISK_BOOTINDEX=1, cd=2) — AND the CD stays attached there:
  # QMP send-key input is dead on no-CD VMs (the console never receives
  # keystrokes) but works whenever an ide-cd device is present.
  local DISK_BOOTINDEX=${QEMU_DISK_BOOTINDEX:-2}
  local CD_BOOTINDEX=1
  [[ $DISK_BOOTINDEX == 1 ]] && CD_BOOTINDEX=2
  local DISK_ARGS=(-drive "if=none,id=disk0,file=$DISK,format=qcow2" \
    -device "virtio-blk-pci,drive=disk0,bootindex=$DISK_BOOTINDEX")
  local CD_ARGS=()
  if [[ ${VM_WITH_CD:-1} == 1 ]]; then
    CD_ARGS=(-drive "if=none,id=cd0,media=cdrom,file=$ISO" \
      -device "ide-cd,drive=cd0,bootindex=$CD_BOOTINDEX")
  fi
  # hostfwd 2222->sshd and 18631->post-install's hardened sshd (:8631 in-guest)
  # KVM when available (Linux builders) — near-native; TCG otherwise (macOS).
  local ACCEL="tcg,thread=multi" CPUOPT=max
  if [[ -w /dev/kvm ]]; then
    ACCEL=kvm
    CPUOPT=host
  fi
  "$QEMU" \
    -accel "$ACCEL" -cpu "$CPUOPT" -smp "$VM_SMP" -m "$VM_MEM" -machine q35 \
    -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
    -drive if=pflash,format=raw,file="$VARS" \
    ${DISK_ARGS[@]+"${DISK_ARGS[@]}"} \
    ${CD_ARGS[@]+"${CD_ARGS[@]}"} \
    -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22,hostfwd=tcp:127.0.0.1:${SSH_PORT_POST}-:8631" \
    -device virtio-net-pci,netdev=n0 \
    -virtfs "local,path=$SHARE_DIR,mount_tag=$SHARE_TAG,security_model=none,id=vshare" \
    -display none -qmp "unix:$MON,server,nowait" &
  sleep 5
  vm_running || { echo "qemu failed to start" >&2; exit 1; }
}

stage_install() {
  [[ -f "$DISK" ]] && { echo "test-disk.qcow2 exists — delete it for a fresh install:"; echo "  rm $DISK"; exit 1; }
  qemu-img create -f qcow2 "$DISK" 40G >/dev/null
  launch_vm
  echo "== waiting for installer prompts (TCG boot is slow) =="
  answer_hostname
  # The P3 won't exist in a VM — cancel autostart to seed the package cache
  # from the 9p share (if filled via fill-pkg-cache.sh), then restart it.
  # Ctrl+C works at any of its prompts.
  answer_protect_none
  qmp keyraw ctrl+c
  sleep 2
  cat > "$DIR/cmds.tmp" <<'EOF'
mkdir -p /share /var/cache/pacman/pkg
mount -t 9p -o trans=virtio,version=9p2000.L vmshare /share
cp -R -n /share/pkg-cache/. /var/cache/pacman/pkg/
bash /root/autostart.sh
EOF
  qmp keysfile "$DIR/cmds.tmp" 4
  answer_hostname
  answer_protect_none
  wait_screen "Type the device" 120 5
  type_keys "/dev/vda"
  qmp keyraw ret
  # hard-target prompt: retype the path to confirm the wipe
  wait_screen "Retype the device path" 60 5
  type_keys "/dev/vda"
  qmp keyraw ret
  wait_screen "Press Enter to start" 60 5
  qmp keyraw ret
  echo "== unattended install running — watch shots/wait-now.png =="
  wait_screen "completed without any errors" 2700 60
  echo "== INSTALL COMPLETE =="
  qmp shot "$DIR/shots/install-done.png" || true
}

stage_prep_ssh() {
  # The installed root is LUKS-encrypted (disk_encryption in the baked
  # config): the chroot prep needs the passphrase to unlock it, and the
  # post-install boot needs it typed at the console. The host-local
  # credentials file is already plaintext on this machine; a copy rides the
  # gitignored share and setup-installed.sh deletes it after use.
  [[ -f "$SHARE_DIR/user_credentials.json" ]] || \
    cp "$REPO/arch/archinstall/user_credentials.json" "$SHARE_DIR/"
  # The installed system registered itself in NVRAM during install; with
  # those boot entries OVMF boots the disk over the DVD even with -boot d
  # (a legacy-BIOS hint). A fresh VM with blank NVRAM enumerates the DVD
  # first again — kill + wipe vars, never reuse a running VM here.
  pkill -f "qemu-system-x86_64.*test-disk" 2>/dev/null || true
  sleep 2
  rm -f "$VARS"
  launch_vm
  # Reboot into the ISO env (cdrom is attached; -boot d puts it first).
  (cd "$DIR" && python3 vm-reset.py reset)
  answer_hostname
  # cancel autostart at the protect prompt — we chroot the existing install,
  # no install should start
  answer_protect_none
  qmp keyraw ctrl+c
  sleep 2
  cat > "$DIR/cmds.tmp" <<'EOF'
mkdir -p /share
mount -t 9p -o trans=virtio,version=9p2000.L vmshare /share
ls /share/setup-installed.sh
bash /share/setup-installed.sh
EOF
  qmp keysfile "$DIR/cmds.tmp" 4
  echo "== chroot prep running (sshd, keys, 9p mount unit) =="
  wait_screen "setup-installed: DONE" 600 10
}

stage_post_install() {
  # A clean powerdown makes qemu EXIT (no -no-shutdown), so the eject+reset
  # dance can't work — launch a FRESH VM with no CD attached instead: the
  # installed disk is then the only bootable device.
  pkill -f "qemu-system-x86_64.*test-disk" 2>/dev/null || true
  sleep 2
  # NB: the CD stays ATTACHED (bootindex=2, disk=1) — QMP send-key input is
  # dead on no-CD VMs (console never receives keystrokes) but works when an
  # ide-cd is present; the disk's bootindex wins so the installed system boots.
  VM_WITH_CD=1 QEMU_DISK_BOOTINDEX=1 launch_vm
  # The installed root is LUKS-encrypted, but setup-installed.sh enrolled a
  # VM-only keyfile (crypttab.initramfs) — the boot unlocks unattended.
  echo "== waiting for a real ssh handshake on :$SSH_PORT (guest boot under TCG is slow) =="
  local ssh_ok=0
  for _ in $(seq 1 60); do
    # NB: nc -z ALWAYS succeeds through slirp hostfwd (qemu accepts, the
    # guest may not answer) — only a real handshake proves sshd is up.
    if ssh -p "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no \
         -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10 \
         root@127.0.0.1 true 2>/dev/null; then
      ssh_ok=1
      break
    fi
    sleep 10
  done
  [[ $ssh_ok == 1 ]] || { echo "sshd never came up on :$SSH_PORT" >&2; exit 1; }
  echo "== running post-install.sh (sudo NOPASSWD was set in prep) — 10-40 min under TCG =="
  # DETACHED, not foreground: post-install hardens sshd (port 8631, root
  # login off) and RESTARTS it — a foreground ssh session dies mid-run at
  # exactly that step. Detached via nohup, log rides the 9p share (readable
  # from the host), and the verify stage reconnects as the user on
  # :18631 (the throwaway key is in both accounts' authorized_keys).
  ssh -p "$SSH_PORT" -i "$KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    root@127.0.0.1 "nohup bash /mnt/testshare/post-install.sh > /mnt/testshare/post-install.log 2>&1 < /dev/null &"
  echo "== post-install running detached; log: arch/test/vm-share/post-install.log =="
  for _ in $(seq 1 90); do
    grep -q "post-install summary" "$REPO/arch/test/vm-share/post-install.log" 2>/dev/null && break
    sleep 30
  done
  grep -q "post-install summary" "$REPO/arch/test/vm-share/post-install.log" 2>/dev/null \
    || { echo "post-install did not reach its summary in 45min — tail of log:" >&2; tail -10 "$REPO/arch/test/vm-share/post-install.log" >&2; exit 1; }
  grep "post-install summary" "$REPO/arch/test/vm-share/post-install.log"
  echo "== post-install finished =="
}

stage_reboot() {
  # A real user reboots after post-install ("Next: reboot") — the hardened
  # sshd port, sddm and user units only come up then. QMP reset needs no
  # guest access (port 22 is already gone once the hardening applied).
  echo "== rebooting the guest to apply the hardened config =="
  qmp reset
  for i in $(seq 1 60); do
    if ssh -p "$SSH_PORT_POST" -i "$KEY" -o StrictHostKeyChecking=no \
         -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10 \
         "${TARGET_USER:-xtc}@127.0.0.1" true 2>/dev/null; then
      echo "guest back up after ~$((i*10))s — hardened sshd on :8631"
      return 0
    fi
    sleep 10
  done
  echo "guest did not come back on :$SSH_PORT_POST within 600s" >&2
  exit 1
}

stage_verify() {
  echo "== verifying post-install outcomes over ssh :$SSH_PORT_POST =="
  # The hardened sshd forbids root (PermitRootLogin no) — connect as the
  # target user and elevate with NOPASSWD sudo per command.
  SSH="ssh -p $SSH_PORT_POST -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null ${TARGET_USER:-xtc}@127.0.0.1"
  $SSH 'echo; echo "--- sshd on 8631:"; sudo -n ss -tlnp | grep 8631
echo "--- multilib:"; sudo -n grep -A1 "^\[multilib\]" /etc/pacman.conf | head -2
echo "--- zram:"; zramctl | head -2
echo "--- sway config:"; ls /home/*/.config/sway 2>/dev/null
echo "--- bootctl:"; sudo -n cat /boot/loader/loader.conf
echo "--- dot-files:"; ls -d /home/*/dot-files 2>/dev/null
echo "--- gaming spot-check:"; sudo -n pacman -Q steam lutris wine 2>/dev/null || pacman -Q | grep -icE "steam|lutris|wine"
echo "--- pkg count:"; sudo -n pacman -Q | wc -l'
}

stage_watch() {
  # View the VM in a window on your desktop (boots the installed disk).
  vm_running && { echo "a headless VM is already running — kill it first: pkill -f qemu-system" >&2; exit 1; }
  rm -f "$VARS" "$MON"
  ensure_vars
  mkdir -p "$SHARE_DIR"
  "$QEMU" \
    -accel tcg,thread=multi -cpu max -smp 4 -m 4096 -machine q35 \
    -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
    -drive if=pflash,format=raw,file="$VARS" \
    -drive file="$DISK",if=virtio,format=qcow2 \
    -netdev "user,id=n0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22,hostfwd=tcp:127.0.0.1:${SSH_PORT_POST}-:8631" \
    -device virtio-net-pci,netdev=n0 \
    -display default,show-cursor=on \
    "$@"
  echo "VM window closed."
}

case "${1:-}" in
  install)      stage_install ;;
  prep-ssh)     stage_prep_ssh ;;
  post-install) stage_post_install ;;
  reboot)       stage_reboot ;;
  verify)       stage_verify ;;
  watch)        stage_watch "$@" ;;
  *) echo "usage: $0 {install|prep-ssh|post-install|reboot|verify|watch}" >&2; exit 1 ;;
esac
