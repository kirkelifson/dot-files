#!/bin/bash
# verify-install.sh — health check for the Arch desktop build (arch/README.md).
# Run as your normal user. Only the QEMU harness (--vm) uses sudo per probe;
# it supplies one line on stdin, never in the command line or environment.
set -u

VM=0
if (( $# )); then
  if [[ $# != 1 || $1 != --vm ]]; then
    echo "Usage: $0 [--vm]" >&2
    exit 2
  fi
  if ! virt=$(systemd-detect-virt --vm) || [[ $virt != qemu && $virt != kvm ]]; then
    echo "--vm is only for a QEMU/KVM guest" >&2
    exit 2
  fi
  set +ax  # no allexport or command tracing of the throwaway login
  unset vm_password
  if ! IFS= read -rs vm_password || [[ -z $vm_password ]]; then
    echo "--vm requires the guest login password on stdin" >&2
    exit 2
  fi
  VM=1
fi

PASS=0; FAIL=0; WARN=0
ok()   { printf '  \033[32m✓\033[0m %s\n' "$1"; PASS=$((PASS+1)); }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$1"; FAIL=$((FAIL+1)); }
warn() { printf '  \033[33m!\033[0m %s\n' "$1"; WARN=$((WARN+1)); }
hdr()  { printf '\n\033[1m== %s ==\033[0m\n' "$1"; }

have() { command -v "$1" >/dev/null 2>&1; }
privileged() {
  if (( VM )); then
    printf '%s\n' "$vm_password" | sudo -kS -p '' "$@"
  else
    "$@"
  fi
}
user_enabled() {
  # Alias, static and enabled-runtime can all return success without permanent enablement.
  local state
  state=$(systemctl --user is-enabled "$1" 2>/dev/null) && [[ $state == enabled ]]
}

hdr "Secure Boot"
if have mokutil && mokutil --sb-state 2>/dev/null | grep -q 'SecureBoot enabled'; then
  ok "Secure Boot: enabled"
else
  warn "Secure Boot not confirmed enabled — arch/README.md §9"
fi
if have sbctl; then sbctl status 2>/dev/null || warn "sbctl present but status failed"; else warn "sbctl not installed"; fi

hdr "Kernel / CPU"
ok "Kernel: $(uname -r)"
PSTATE=$(cat /sys/devices/system/cpu/amd_pstate/status 2>/dev/null)
[[ $PSTATE == active ]] && ok "amd_pstate: active" || warn "amd_pstate: '${PSTATE:-missing}' (want active)"
have sensors && ok "lm_sensors present: $(sensors -u 2>/dev/null | awk -F': ' '/temp1_input/{printf "%.0f°C\n",$2; exit}')"

hdr "GPU (expect AMD / RADV)"
for p in mesa lib32-mesa vulkan-radeon lib32-vulkan-radeon vulkan-tools lib32-vulkan-icd-loader; do
  if pacman -Q "$p" >/dev/null 2>&1; then ok "$p installed"; else bad "$p MISSING"; fi
done
# Numeric PCI display class (03xx) + vendor (1002) distinguishes passthrough
# from emulated VGA. Neither an AMD CPU nor a failed probe is a GPU test.
AMD_RUNTIME=1
if ! PCI=$(lspci -n) || [[ -z $PCI ]]; then
  bad "Could not inventory PCI devices (pciutils)"
elif ! grep -Eq '^[^ ]+ 03[[:xdigit:]]{2}: 1002:' <<< "$PCI"; then
  if (( VM )); then
    AMD_RUNTIME=0
    echo "  SKIP AMD runtime: no AMD display controller in guest"
  else bad "No AMD display controller found via lspci"; fi
else
  ok "AMD display controller present"
fi
if (( AMD_RUNTIME )); then
  if lsmod | grep -q '^amdgpu '; then ok "amdgpu kernel module loaded"; else bad "amdgpu module not loaded"; fi
  if VULKAN_INFO=$(vulkaninfo --summary 2>/dev/null) && grep -qi radv <<< "$VULKAN_INFO"; then
    ok "Vulkan ICD: RADV (AMD) present"
  else
    bad "No working RADV Vulkan ICD — check vulkan-radeon and lib32-vulkan-radeon"
  fi
  if grep -qi nvidia <<< "$VULKAN_INFO"; then warn "NVIDIA ICD also present — check driver selection"; fi
  if vainfo 2>/dev/null | grep -q 'VA-API'; then ok "VA-API working (video decode)"
  else warn "vainfo (libva-utils) produced no VA-API entry points"; fi
fi

hdr "Display / refresh / VRR"
if (( VM )) && [[ -z ${SWAYSOCK:-} && -z ${WAYLAND_DISPLAY:-} ]]; then
  echo "  SKIP refresh/VRR: no graphical session in guest"
elif have swaymsg && [ -n "${SWAYSOCK:-}" ]; then
  swaymsg -t get_outputs -p 2>/dev/null | grep -qE '3840x2160 @ 14[34]\.' \
    && ok "144 Hz mode active (sway)" \
    || warn "No 3840x2160@144 mode — check swaymsg -t get_outputs and DP-1/DSC"
  swaymsg -t get_outputs -p 2>/dev/null | grep -qi 'Adaptive sync: enabled' \
    && ok "Adaptive sync (VRR) enabled" || warn "Adaptive sync off — check the adaptive_sync line in arch/sway/config"
elif have wlr-randr && [ -n "${WAYLAND_DISPLAY:-}" ]; then
  wlr-randr 2>/dev/null | grep -q '3840x2160@144' \
    && ok "144 Hz mode active (wlr-randr)" \
    || warn "No 3840x2160@144 mode — run wlr-randr and check DP-1/DSC"
  wlr-randr 2>/dev/null | grep -qi 'adaptive-sync.*enabled\|adaptive.*on' \
    && ok "Adaptive sync (VRR) enabled" || warn "Adaptive sync off — check the output block in arch/sway/config"
elif have kscreen-doctor; then
  kscreen-doctor -o 2>/dev/null | grep -Ei '3840x2160.*144|mode.*144' >/dev/null \
    && ok "144 Hz mode active" || warn "144 Hz not detected — check kscreen-doctor -o and DisplayPort/DSC"
  kscreen-doctor -o 2>/dev/null | grep -qi 'adaptiveSync.*enabled\|adaptive.*true' \
    && ok "Adaptive sync (VRR) enabled" || warn "Adaptive sync not confirmed — enable per-monitor in KDE Display settings"
elif have hyprctl; then
  hyprctl monitors 2>/dev/null | grep -q '@144' && ok "144 Hz mode active (Hyprland)" || warn "No @144 mode in hyprctl monitors"
  warn "VRR: check hyprctl monitors 'vrr' field while a game is fullscreen"
else
  warn "No compositor session detected — display checks need a running Wayland session"
fi

hdr "sway WM"
[[ -f "$HOME/.config/sway/config" ]] && ok "\$HOME/.config/sway/config installed" \
  || bad "sway config missing — run post-install.sh or install dot-files/arch/sway/config"
pacman -Q sway >/dev/null 2>&1 && ok "sway installed" || bad "sway MISSING"
for p in waybar foot wofi mako swaylock swayidle grim slurp cliphist playerctl brightnessctl polkit-gnome xdg-desktop-portal-wlr pamixer dex gammastep asciiquarium; do
  pacman -Q "$p" >/dev/null 2>&1 && ok "$p installed" || warn "$p missing (sway companion)"
done

hdr "Dual boot / firmware entries"
if EFI=$(privileged efibootmgr); then
  ORDER=$(awk '/^BootOrder:/{print $2}' <<< "$EFI")
  ARCH_NUM=$(awk -v order=",$ORDER," '
    /^Boot[[:xdigit:]]{4}\*[[:space:]]+Linux Boot Manager([[:space:]]|$)/ {
      id=substr($1,5,4); if (index(order, "," id ",")) {print id; exit}
    }' <<< "$EFI")
  WIN=$(awk '/^Boot[[:xdigit:]]{4}.*Windows Boot Manager/{print $1; exit}' <<< "$EFI")
  if [[ -z $ARCH_NUM ]]; then
    bad "No active 'Linux Boot Manager' NVRAM entry in BootOrder ($ORDER)"
  elif [[ ${ORDER%%,*} == "$ARCH_NUM" ]]; then
    ok "Linux Boot Manager first in BootOrder ($ORDER)"
  else
    ok "Linux Boot Manager registered: Boot$ARCH_NUM"
    warn "Arch not first: BootOrder=$ORDER (review with efibootmgr)"
  fi
  [[ -n $WIN  ]] && ok "Windows boot entry present: $WIN" || warn "No Windows entry (expected if dual booting)"
  if [[ -r /boot || $VM == 1 ]]; then
    for image in /boot/EFI/BOOT/BOOTX64.EFI /boot/EFI/systemd/systemd-bootx64.efi /boot/initramfs-linux-fallback.img; do
      if privileged test -s "$image"; then ok "$image present"; else bad "$image missing or unreadable"; fi
    done
  else
    warn "/boot not readable as this user (fmask 0177) — boot file checks skipped (verify with: sudo ls /boot/EFI/BOOT)"
  fi
  # Preset check works without root — catches archinstall's default-only preset
  PRESET=/etc/mkinitcpio.d/linux.preset
  if grep -Eq '^PRESETS=\([^#)]*\bfallback\b' "$PRESET"; then
    ok "mkinitcpio preset includes fallback"
  else
    bad "mkinitcpio preset unreadable or missing fallback — check $PRESET"
  fi
  if BOOT_STATUS=$(privileged bootctl status 2>/dev/null) && [[ $BOOT_STATUS == *systemd-boot* ]]; then
    ok "systemd-boot installed and reporting"
  elif (( ! VM )) && [[ ! -r /boot ]]; then warn "Cannot inspect boot status as this user — check sudo bootctl status"
  else bad "bootctl does not report systemd-boot"; fi
else
  bad "Cannot read NVRAM with efibootmgr — check package, permissions and EFI variables"
fi

hdr "Filesystem (btrfs layout from arch/README.md §2)"
# -M requires an actual mountpoint (not / as the parent of an unmounted
# /boot). Compare filesystem UUIDs, not kernel names or the outer LUKS UUID.
check_mount() {
  local point=$1 type=$2 root=$3 config live source fs options uuid actual fsroot flags
  if ! config=$(findmnt --fstab --nofsroot -rn -o SOURCE,FSTYPE,OPTIONS -M "$point") ||
     ! live=$(findmnt -rn -o UUID,FSTYPE,FSROOT,OPTIONS -M "$point") ||
     [[ $config == *$'\n'* || $live == *$'\n'* ]]; then
    bad "$point must have one fstab entry and one live mount"
    return
  fi
  read -r source fs options <<< "$config"
  read -r uuid actual fsroot flags <<< "$live"
  if [[ -z $uuid || $source != "UUID=$uuid" || $fs != "$type" || $actual != "$type" || $fsroot != "$root" || ,$options, == *,noauto,* ]]; then
    bad "$point: expected persistent $type ($root); fstab: $config; live: $live"
  elif [[ $point == / && ,$options, != *,subvol=@,* && ,$options, != *,subvol=/@,* ]]; then
    bad "fstab must mount the @ root subvolume: $options"
  else
    ok "$point matches fstab: $source $type ($fsroot)"
    if [[ ,$flags, == *,ssd,* ]]; then ok "$point mounted with ssd option"; fi
  fi
}
check_mount / btrfs /@
check_mount /boot vfat /
warn "RealTimeIsUniversal not verifiable from Linux — set it once in Windows (post-install.sh prints the command)"

hdr "Time"
if have timedatectl; then
  timedatectl show -p NTPSynchronized --value 2>/dev/null | grep -q yes && ok "NTP time synchronized" \
    || warn "NTP not synchronized yet: timedatectl set-ntp true"
  timedatectl show -p Timezone --value 2>/dev/null | grep -q America/New_York && ok "timezone America/New_York" \
    || warn "timezone: $(timedatectl show -p Timezone --value 2>/dev/null) (expected America/New_York)"
else
  warn "timedatectl missing (systemd?)"
fi

hdr "Memory / swap"
Z=$(zramctl --output DISKSIZE 2>/dev/null | awk 'NR==2{print $1}')
[[ -n $Z ]] && ok "zram active: $Z" || warn "zram not active (systemd-zram-setup@zram0)"

hdr "Snapshots (snapper)"
if have snapper; then
  ok "snapper installed"
  [[ -d /.snapshots ]] && ok "/.snapshots present" || warn "/.snapshots missing — create the snapper config (Arch Wiki: Snapper)"
  systemctl is-enabled --quiet snapper-timeline.timer && ok "snapper-timeline.timer enabled (hourly snapshots)" \
    || warn "snapper-timeline.timer not enabled — automatic snapshots are off"
  systemctl is-enabled --quiet snapper-cleanup.timer && ok "snapper-cleanup.timer enabled" \
    || warn "snapper-cleanup.timer not enabled — old snapshots accumulate forever"
else
  warn "snapper not installed — no rollback safety net for updates"
fi

hdr "Update visibility"
if have checkupdates; then
  ok "checkupdates available (pacman-contrib)"
else
  warn "checkupdates missing (pacman-contrib) — the weekly update nudge has nothing to run"
fi

if have paru; then
  ok "paru available (AUR packages included in the update nudge)"
else
  warn "paru missing — the update nudge covers repos only; AUR updates stay invisible"
fi
if systemctl --user is-enabled --quiet check-updates.timer 2>/dev/null; then
  ok "check-updates.timer enabled (weekly update nudge)"
else
  warn "check-updates.timer not enabled — pending updates are invisible (arch/systemd/user)"
fi

hdr "Services"
for svc in NetworkManager sddm; do
  systemctl is-active --quiet "$svc" && ok "$svc running" || bad "$svc not running"
done
have bluetoothctl && { systemctl is-active --quiet bluetooth && ok "bluetooth running" || warn "bluetooth service off"; } || warn "bluez not installed"

hdr "Wi-Fi"
WIFIDEV=""
for _d in /sys/class/net/wl*; do
  [[ -e $_d ]] && { WIFIDEV=${_d##*/}; break; }
done
if [[ -n $WIFIDEV ]]; then
  WDRV=$(sed -n 's/^DRIVER=//p' "/sys/class/net/$WIFIDEV/device/uevent" 2>/dev/null | head -1)
  ok "Wi-Fi device: $WIFIDEV (driver: ${WDRV:-unknown})"
  if [[ -n $WDRV && -d /sys/module/$WDRV ]]; then
    ok "driver module loaded: $WDRV"
  else
    warn "driver module $WDRV not loaded — check linux-firmware / dmesg"
  fi
  if rfkill list wifi 2>/dev/null | grep -q 'blocked: yes'; then
    warn "Wi-Fi rfkill-blocked (run: rfkill unblock wifi)"
  else
    ok "not rfkill-blocked"
  fi
  if nmcli -t -f WIFI radio 2>/dev/null | grep -q disabled; then
    ok "radio off by default (opt-in — the waybar wifi module enables it)"
  else
    warn "radio enabled — kit default is off (nmcli radio wifi off)"
  fi
else
  warn "no Wi-Fi device (fine if this machine has none)"
fi

hdr "SSH (port 8631, pubkey auth)"
if systemctl is-active --quiet sshd && systemctl is-enabled --quiet sshd; then ok "sshd enabled and running"
else bad "sshd not enabled and running (systemctl enable --now sshd)"; fi
# OpenSSH -G prints the effective config without requiring private host keys.
# In the guest also require the privileged validity checks performed by -T.
SSH_MODE=-G
if (( VM )); then SSH_MODE=-T; fi
if SSH_RAW=$(privileged sshd "$SSH_MODE"); then
  # OpenSSH 10.7 dump mode is mixed case ("Port 8631"); 10.6 and earlier were
  # all lowercase — normalize so the checks below are version-independent.
  SSH_CONFIG=$(tr '[:upper:]' '[:lower:]' <<< "$SSH_RAW")
  SSH_OK=1
  for expected in 'port 8631' "allowusers $USER" 'pubkeyauthentication yes' \
      'passwordauthentication no' 'kbdinteractiveauthentication no' 'permitrootlogin no' \
      'x11forwarding no' 'maxauthtries 3'; do
    if [[ $(grep "^${expected%% *} " <<< "$SSH_CONFIG") != "$expected" ]]; then
      bad "Effective sshd config: expected only '$expected' — check Include order and overrides"
      SSH_OK=0
      break
    fi
  done
  if (( SSH_OK )); then
    ok "Effective sshd config: port 8631, public key only for $USER, no root login"
  fi
elif (( VM )); then bad "Cannot inspect effective sshd policy (sudo sshd -T)"
else warn "Effective sshd policy unverified — check permissions and sudo sshd -T"; fi
if LISTENERS=$(privileged ss -Hltnp) && awk -v require_owner="$VM" '
    $4 ~ /:8631$/ && (!require_owner || /"sshd",/) {found=1}
    $4 ~ /:22$/ || (/"sshd",/ && $4 !~ /:8631$/) {other=1}
    END {exit !found || other}' <<< "$LISTENERS"; then
  if (( VM )); then ok "sshd listening only on 8631"
  else ok "8631 listening, 22 closed (confirm owner with sudo ss -Hltnp)"; fi
else
  bad "Expected an SSH listener on 8631 and none on port 22 — inspect sudo ss -Hltnp"
fi
[[ -s "$HOME/.ssh/authorized_keys" ]] && ok "authorized_keys present ($(grep -cE '^(ssh-|ecdsa-|sk-)' "$HOME/.ssh/authorized_keys") key(s))" \
  || bad "\$HOME/.ssh/authorized_keys empty/missing — add keys in \$HOME/dot-files/arch/ssh/authorized_keys, then re-run post-install.sh"

hdr "Packages (spot checks)"
for p in fish git neovim tmux steam gamemode mangohud lutris protontricks corectrl btrfs-progs podman; do
  pacman -Q "$p" >/dev/null 2>&1 && ok "$p installed" || bad "$p MISSING"
done
pacman -Q lib32-mangohud >/dev/null 2>&1 && ok "lib32-mangohud installed" || bad "lib32-mangohud MISSING (multilib enabled?)"
grep -q '^\[multilib\]' /etc/pacman.conf 2>/dev/null && ok "[multilib] enabled in pacman.conf" || bad "[multilib] NOT enabled"

hdr "Dot-files"
TREE="$HOME/dot-files"
if [[ -x $TREE/install && -s $TREE/arch/post-install.sh && -s $TREE/arch/verify-install.sh \
      && ( $VM == 1 || -e $TREE/.git ) ]]; then
  ok "dot-files checkout ($TREE)"
  [[ $(getent passwd "$USER" | cut -d: -f7) == *fish* ]] && ok "fish is your login shell" || warn "login shell is not fish (chsh needed)"
  [[ -L $HOME/.tmux.conf ]] && ok ".tmux.conf linked" || warn ".tmux.conf not symlinked — run ./install in ~/dot-files"
else
  bad "\$HOME/dot-files missing or incomplete"
fi

hdr "Gaming runtime"
CONFDIR="$HOME/.local/share/Steam"
[[ -d $CONFDIR ]] && ok "Steam prefix exists" || warn "Steam not yet run (first launch creates prefix)"
have gamemoderun && ok "gamemoderun available" || bad "gamemoderun missing"
have mangohud && ok "mangohud available" || bad "mangohud missing"

hdr "Sunshine (game streaming host)"
pacman -Q sunshine >/dev/null 2>&1 && ok "sunshine installed" || bad "sunshine MISSING (headline kit feature)"
if [[ -x /usr/bin/sunshine ]] && getcap /usr/bin/sunshine 2>/dev/null | grep -q cap_sys_admin; then
  ok "setcap caps on /usr/bin/sunshine (rootless capture works)"
else
  bad "sunshine lacks cap_sys_admin — re-run post-install.sh's setcap step (or sudo setcap cap_sys_admin,cap_sys_nice+ep /usr/bin/sunshine)"
fi
SUNSHINE_UNIT=app-dev.lizardbyte.app.Sunshine.service
if ! user_enabled "$SUNSHINE_UNIT"; then SUNSHINE_UNIT=sunshine.service; fi
if ! user_enabled "$SUNSHINE_UNIT"; then
  bad "Sunshine user unit not enabled — check app-dev.lizardbyte.app.Sunshine.service and sunshine.service"
else
  ok "$SUNSHINE_UNIT enabled"
  if (( VM )) && [[ -z ${SWAYSOCK:-} && -z ${WAYLAND_DISPLAY:-} ]]; then
    echo "  SKIP Sunshine capture: no graphical session in guest"
  elif systemctl --user is-active --quiet "$SUNSHINE_UNIT"; then ok "$SUNSHINE_UNIT active"
  else warn "Sunshine enabled but not running — check the graphical session"; fi
fi
systemctl is-active --quiet avahi-daemon && ok "avahi-daemon running (Moonlight mDNS discovery)" \
  || warn "avahi-daemon off — Moonlight discovery disabled (direct IP still works)"

hdr "Audio (PipeWire stack)"
for p in pipewire pipewire-pulse wireplumber; do
  pacman -Q "$p" >/dev/null 2>&1 && ok "$p installed" || bad "$p MISSING (this was the manual fix once — keep it checked)"
done
for u in pipewire.socket pipewire-pulse.socket wireplumber.service; do
  if user_enabled "$u"; then ok "$u enabled"; else bad "$u not enabled"; fi
done
for u in pipewire.socket pipewire-pulse.socket pipewire.service pipewire-pulse.service wireplumber.service; do
  if systemctl --user is-failed --quiet "$u"; then bad "$u failed"
  elif systemctl --user is-active --quiet "$u"; then ok "$u active"
  elif [[ $u == *.socket || ( $u == pipewire.service && $VM == 0 ) ]]; then bad "$u not active (check user manager)"
  else warn "$u inactive — may be waiting for an audio client"; fi
done

hdr "Timers / maintenance"
for t in btrfs-scrub@-.timer paccache.timer reflector.timer; do
  systemctl is-enabled --quiet "$t" 2>/dev/null && ok "$t enabled" || warn "$t not enabled (post-install.sh sets it)"
done
systemctl is-active --quiet smartd && ok "smartd running (self-tests)" || warn "smartd not running"
systemctl is-active --quiet systemd-oomd && ok "systemd-oomd active (runaway-memory killer)" \
  || warn "systemd-oomd off — the user@.service.d/10-oomd.conf drop-in does nothing without it"
[[ -f /etc/systemd/system/user@.service.d/10-oomd.conf ]] && ok "oomd ManagedOOM drop-in present" \
  || warn "oomd drop-in missing — oomd won't act on the user slice"

hdr "User units (arch/systemd/user)"
for u in check-updates.timer mem-watch.timer ssh-agent.service sway-session-save.timer; do
  systemctl --user is-enabled --quiet "$u" 2>/dev/null && ok "$u enabled" || warn "$u not enabled (systemctl --user enable --now $u)"
done

hdr "Kernel / hardware tuning"
grep -qs '^options amdgpu runpm=0$' /etc/modprobe.d/amdgpu-runpm.conf \
  && ok "amdgpu runpm=0 (VRR stability across DPMS)" \
  || warn "amdgpu-runpm.conf missing — VRR re-enable can race resume"
[[ -e /etc/udev/rules.d/60-io-scheduler.rules ]] && ok "I/O scheduler udev rule present" \
  || warn "60-io-scheduler.rules missing — NVMe scheduler is kernel default"
grep -qs 'resume=' /proc/cmdline && ok "hibernation resume= on kernel cmdline" \
  || warn "no resume= on cmdline — hibernate not wired (bin/arch/hibernate-setup)"
[[ -f /etc/firefox/policies/policies.json ]] && ok "Firefox policies installed" \
  || warn "Firefox policies missing (post-install.sh writes them)"

hdr "Firewall (nftables, LAN-only inbound)"
# Inspect the live table, not a file marker or an unrelated output policy.
# nft sorts and wraps sets on output. Compare the members, not their order.
kit_firewall() {
  python3 -I -c '
import re, sys
text = re.sub(r"#.*", "", sys.stdin.read())
def require(pattern, block):
    m = re.search(pattern, block, re.M)
    if not m:
        sys.exit(1)
    return m

require(r"^table inet filter \{", text)
addresses = require(r"set private_v4 \{[^{}]*elements\s*=\s*\{([^}]+)\}", text)[1]
if set(re.split(r",\s*", addresses.strip())) != {"10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "100.64.0.0/10"}:
    sys.exit(1)
chain = require(r"(?s)^\s*chain input \{(.*?)^\s*\}", text)[1]
chain = re.sub(r",\s*", ",", chain)
require(r"^\s*type filter hook input priority (?:filter|0); policy drop;", chain)
for proto, expected in [("tcp", {"8631", "47984", "47989", "47990", "48010"}),
                        ("udp", {"47998-48002", "48010", "5353"})]:
    ports = require(r"^\s*ip saddr @private_v4 " + proto + r" dport \{ ([^}]+) \} accept\s*$", chain)[1]
    if set(ports.split(",")) != expected:
        sys.exit(1)
require(r"^\s*ct state established,related accept\s*$", chain)
# No catch-all accept, alternate jump or extra open port ahead of the drop.
for line in chain.splitlines():
    line = line.strip()
    if not line or line.startswith("type filter hook input "):
        continue
    if not re.fullmatch(r"iifname \"lo\" accept|ct state established,related accept|ct state invalid drop|udp dport 68 accept|"
                        r"ip saddr @private_v4 (?:meta l4proto (?:icmp|1)|(?:tcp|udp) dport \{ [0-9,-]+ \}) accept|"
                        r"meta l4proto (?:ipv6-icmp|icmpv6|58) accept|ip6 saddr fe80::/10 udp dport 5353 accept", line):
        sys.exit(1)
if chain.count(" dport {") != 2:
    sys.exit(1)
'
}
if ! systemctl is-enabled --quiet nftables.service || ! systemctl is-active --quiet nftables.service; then
  # Report WHY before the table comparison is skipped: never enabled, failed
  # at boot, or stuck activating all need different follow-ups. Unprivileged
  # show/journal may be denied on a real box — empty fields then.
  bad "nftables.service must be enabled and active (is-enabled: $(systemctl is-enabled nftables.service 2>&1), is-active: $(systemctl is-active nftables.service 2>&1), $(systemctl show nftables.service -p SubState,Result,ExecMainCode,ExecMainStatus 2>/dev/null | tr '\n' ' ')journal: $(journalctl -u nftables.service -b --no-pager -n 3 -o cat 2>/dev/null | tr '\n' ' | '))"
elif ! LIVE_TABLE=$(LC_ALL=C privileged nft -n list table inet filter 2>&1); then
  if (( ! VM )) && [[ $LIVE_TABLE == *'not permitted'* || $LIVE_TABLE == *'Permission denied'* ]]; then
    warn "No permission to inspect live firewall — verify with sudo nft -n list table inet filter"
  else
    bad "Cannot inspect live inet filter table: $LIVE_TABLE"
  fi
elif kit_firewall <<< "$LIVE_TABLE"; then
  ok "Active nftables input policy: default drop with private IPv4 SSH and streaming rules"
else
  bad "Live inet filter policy differs from the kit — inspect sudo nft -n list table inet filter"
fi

unset vm_password
printf '\n\033[1mResult:\033[0m %d pass, %d fail, %d warn\n' "$PASS" "$FAIL" "$WARN"
[[ $FAIL -eq 0 ]] && echo "All hard checks passed — fix the warns at your leisure." || echo "Fix the ✗ items above (arch/README.md has the sections)."
exit $FAIL
