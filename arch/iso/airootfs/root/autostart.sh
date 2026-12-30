#!/bin/bash
# dot-files/iso/airootfs/root/autostart.sh — runs on boot of the live ISO (as root, via /root/.zprofile).
# Boots into the unattended archinstall (4.x) using the bundled config — but first
# shows the drive inventory and lets the user confirm or override the target.
set -e
CONFIG_DIR=/root/archinstall-config
CONFIG="$CONFIG_DIR/user_configuration.json"

# Hostname comes first: quick, non-destructive, and it feeds the config
# patch below. Bare Enter accepts the random suggestion drawn from
# hostnames.txt (shipped in this ISO root); a typed name overrides it.
SUGGESTED_HOST="$(shuf -n1 "$CONFIG_DIR/hostnames.txt" 2>/dev/null || echo arch-desktop)"
while true; do
  read -r -p "Hostname for the new system [Enter = '$SUGGESTED_HOST']: " NEW_HOST
  NEW_HOST="${NEW_HOST,,}" # hostnames are lowercase by convention
  NEW_HOST="${NEW_HOST:-$SUGGESTED_HOST}"
  if [[ $NEW_HOST =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]; then
    break
  fi
  echo "  Invalid hostname (a-z 0-9 and hyphens, no leading/trailing hyphen) — try again."
done
echo ">>> Hostname: $NEW_HOST"

# Hint the likely Arch target: disks WITHOUT a Windows marker (BitLocker or
# NTFS partition = a Windows system disk, with or without BitLocker enabled).
# Same rule as the hard guard below and local-drives' candidate filter.
# Hardware-blind; only a HINT — the user still types the target explicitly below.
CANDIDATES=$(comm -23 \
  <(lsblk -drno PATH,TYPE | awk '$2 == "disk" { print $1 }' | sort -u) \
  <(lsblk -rno PATH,TYPE,FSTYPE,PKNAME | awk '($3 == "BitLocker" || $3 == "NTFS") && $4 != "" { print "/dev/" $4 }' | sort -u))
if [[ "$(echo "$CANDIDATES" | grep -c .)" -eq 1 ]]; then
  DETECTED="$CANDIDATES"
  echo "Detected $DETECTED as the only disk without a Windows (BitLocker/NTFS) install — suggested target (you still type it below)."
else
  DETECTED=""
  echo "NOTE: could not uniquely identify the Arch target disk (candidates: '$CANDIDATES')."
  echo "      Pick the target from the inventory below by MODEL/SERIAL."
fi

echo ""
echo "=============== Drive inventory ==============="
lsblk -d -o NAME,MODEL,SERIAL,SIZE,TYPE
echo "--- stable /dev/disk/by-id paths (whole disks only) ---"
# ls -l is deliberate: it shows the symlink targets (model/serial are
# embedded in the by-id names, which is the point of this listing).
# shellcheck disable=SC2012
ls -l /dev/disk/by-id/ | awk '/nvme|mmcblk|sd[a-z]+$/ && !/part/'
echo "==============================================="
echo ""
echo "Nothing about the target layout is assumed: check the MODEL/SERIAL"
echo "columns above yourself — device enumeration is NOT guaranteed, so the"
echo "inventory is the source of truth, not the path. A disk containing a"
echo "BitLocker or NTFS partition is a Windows system disk and will be refused."
echo ""

# Boot-time protect list: mark disks that must NEVER be wiped this boot.
# Reconfigure on every install — nothing about it is baked into the ISO.
# The automatic guard below complements this (a disk WITH a BitLocker or
# NTFS partition is refused regardless of this list).
PROTECTED=""
while true; do
  read -r -p "Disks to PROTECT from wiping (space-separated device paths, Enter = none): " PROTECTED
  if [[ -z $PROTECTED ]]; then break; fi
  ok=1
  for d in $PROTECTED; do
    if [[ ! -b $d ]]; then
      echo "  '$d' is not a block device — re-enter the list."
      ok=0
    fi
  done
  if [[ $ok == 1 ]]; then break; fi
done

# Require explicit input: bare Enter NEVER proceeds with any default, so a
# wrong proposal cannot be accepted by accident. Target is confirmed by
# retyping the exact device path after seeing its model/serial/size.
while true; do
  read -r -p "Type the device to wipe and install to (e.g. /dev/nvme0n1): " TARGET
  if [[ -z "$TARGET" ]]; then
    echo "  You must type the device explicitly — there is no silent default."
    continue
  fi
  if [[ ! -b "$TARGET" ]]; then
    echo "  '$TARGET' is not a block device — try again."
    continue
  fi
  # Protected-list guard (boot-time, user-set) — the disk itself or any of
  # its partitions is refused.
  for d in $PROTECTED; do
    if [[ $TARGET == "$d" || $TARGET == "$d"* ]]; then
      echo "  *** '$d' IS ON YOUR PROTECTED LIST — refusing to wipe it. ***"
      continue 2
    fi
  done
  # Hardware-blind guard (works on ANY machine — no model names in the kit):
  # a disk with a BitLocker OR NTFS partition is a Windows system disk —
  # BitLocker-off Windows installs (Win10 Home, or disabled on a Win11 box)
  # still carry a bootable NTFS. Data-only NTFS disks are refused too; the
  # escape hatch for that edge case is running plain `archinstall` manually.
  if lsblk -r -o FSTYPE "$TARGET" 2> /dev/null | grep -Eq 'BitLocker|NTFS'; then
    echo "  *** THIS DISK CONTAINS A BitLocker/NTFS PARTITION — refuses as a WINDOWS SYSTEM DISK (root users may run plain 'archinstall' manually in emergencies). ***"
    continue
  fi
  TARGET_MODEL=$(lsblk -d -n -o MODEL "$TARGET")
  TARGET_SERIAL=$(lsblk -d -n -o SERIAL "$TARGET")
  # -b for bytes (plain integer for numfmt; human units like '40G' need --from)
  TARGET_SIZE_H=$(lsblk -b -d -n -o SIZE "$TARGET" 2>/dev/null | numfmt --to=iec --suffix=B 2>/dev/null || echo "?")
  echo ""
  echo "  $TARGET = ${TARGET_MODEL:-unknown model} / serial ${TARGET_SERIAL:-?} / ${TARGET_SIZE_H:-?}"
  read -r -p "  Retype the device path exactly to confirm wiping it: " CONFIRM
  if [[ "$CONFIRM" == "$TARGET" ]]; then
    break
  fi
  echo "  Confirmation did not match — starting over."
done

# Patch the config for the chosen target: hostname (chosen above), device
# path, and the root partition sized to "rest of disk" (ESP is 1 GiB starting
# at 1 MiB; leave 1 MiB GPT tail).
python3 - "$CONFIG" "$TARGET" "$NEW_HOST" <<'PYEOF'
import json, subprocess, sys

config_path, target, hostname = sys.argv[1], sys.argv[2], sys.argv[3]
ESP_MIB, ROOT_START_MIB, TAIL_MIB = 1024, 1025, 1

total_bytes = int(subprocess.check_output(
    # -d = the disk only: without it, lsblk also lists children
    # (partitions), and a disk with anything on it yields two lines.
    ["lsblk", "-b", "-d", "-n", "-o", "SIZE", target]).strip())
root_mib = total_bytes // (1024 * 1024) - ROOT_START_MIB - TAIL_MIB
if root_mib < 10:
    sys.exit(f"target {target} too small for the layout ({total_bytes} bytes)")

sector = {"unit": "B", "value": 512}
size = lambda v, unit: {"unit": unit, "value": v, "sector_size": sector}

cfg = json.load(open(config_path))
cfg["hostname"] = hostname
mod = cfg["disk_config"]["device_modifications"][0]
mod["device"] = target
esp, root = mod["partitions"]
esp["start"], esp["size"] = size(1, "MiB"), size(ESP_MIB, "MiB")
root["start"], root["size"] = size(ROOT_START_MIB, "MiB"), size(root_mib, "MiB")

json.dump(cfg, open(config_path, "w"), indent=2)
print(f"config patched: hostname={hostname} device={target} esp=1GiB root={root_mib}GiB")
PYEOF

# Final sanity display before anything destructive happens.
MODEL=$(lsblk -d -n -o MODEL "$TARGET")
echo ""
echo ">>> Arch will be installed to: $TARGET ($MODEL) — the disk will be WIPED."
read -r -p ">>> Press Enter to start, or Ctrl+C to abort."

CREDS_ARGS=()
[[ -f "$CONFIG_DIR/user_credentials.json" ]] && CREDS_ARGS=(--creds "$CONFIG_DIR/user_credentials.json")

echo ">>> Starting archinstall — live progress below (full log: /var/log/archinstall/install.log)"

archinstall \
  --config "$CONFIG" \
  "${CREDS_ARGS[@]}" \
  --silent &
INSTALL_PID=$!

# --silent suppresses the console; tail the log so progress is visible.
# -F waits for the log to appear; --pid exits tail when archinstall does.
tail -n +1 -F /var/log/archinstall/install.log --pid "$INSTALL_PID"
wait "$INSTALL_PID" || archinstall  # fall back to interactive if the config path fails

echo "Install finished. Reboot with 'reboot' when ready (remove USB)."
