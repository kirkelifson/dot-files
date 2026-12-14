#!/usr/bin/env bash
# arch/flash-usb.sh — write the built ISO to a USB stick (macOS or Linux).
#
# Usage:
#   ./arch/find-usb.sh              # first: find your USB device id
#   ./arch/flash-usb.sh /dev/rdisk4 # macOS — you must supply the device
#   ./arch/flash-usb.sh /dev/sdb    # Linux  — you must supply the device
#
# The device is REQUIRED and the whole disk is overwritten.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OS="$(uname -s)"
DEV="${1:-}"

if [[ -z "$DEV" ]]; then
  echo "error: no device given." >&2
  echo "Run ./arch/find-usb.sh to identify your USB stick, then:" >&2
  echo "  $0 /dev/rdiskN   # macOS" >&2
  echo "  $0 /dev/sdX      # Linux" >&2
  exit 1
fi

ISO="$(ls -t "$SCRIPT_DIR"/iso/out/*.iso 2>/dev/null | head -n1 || true)"
if [[ -z "${ISO:-}" ]]; then
  echo "error: no ISO found in $SCRIPT_DIR/iso/out/ — run ./arch/build-iso.sh first" >&2
  exit 1
fi
echo "ISO: $ISO ($(du -h "$ISO" | cut -f1))"
echo "Target: $DEV  (entire disk will be overwritten)"

case "$OS" in
  Darwin)
    # Accept both /dev/diskN and /dev/rdiskN; normalize to rdisk for dd.
    if [[ ! $DEV =~ ^/dev/r?disk[0-9]+$ ]]; then
      echo "error: $DEV is not a whole disk — run ./arch/find-usb.sh" >&2
      exit 1
    fi
    [[ "$DEV" == /dev/disk* ]] && DEV="${DEV/disk/rdisk}"
    DISK="${DEV/rdisk/disk}"   # unmount/eject need the block device
    if [[ $(diskutil info -plist "$DISK" | plutil -extract Internal raw -o - -) != false ]]; then
      echo "error: $DISK is not an external disk — run ./arch/find-usb.sh" >&2
      exit 1
    fi
    diskutil unmountDisk "$DISK"
    sudo dd "if=$ISO" "of=$DEV" bs=4m status=progress
    diskutil eject "$DISK"
    echo "Done. $DEV written with $(basename "$ISO") and ejected."
    ;;
  Linux)
    if ! device=$(readlink -f -- "$DEV") \
      || ! details=$(lsblk -dnro TYPE,TRAN -- "$device") \
      || [[ $details != 'disk usb' ]]; then
      echo "error: $DEV is not a whole USB disk — run ./arch/find-usb.sh" >&2
      exit 1
    fi
    DEV=$device
    # Raw output escapes whitespace in MOUNTPOINTS. Refuse active mapped
    # devices and swap, and use lsblk's device tree instead of a name glob.
    inventory=$(lsblk -rno PATH,TYPE,MOUNTPOINTS -- "$DEV")
    while read -r device type mounts; do
      if [[ $type != disk && $type != part ]]; then
        echo "error: $device is an active $type device; disconnect it before flashing" >&2
        exit 1
      fi
      case "\x0a${mounts}\x0a" in
        *'\x0a/\x0a'*|*'\x0a[SWAP]\x0a'*)
          echo "error: $device is in use by the running system" >&2
          exit 1 ;;
      esac
    done <<< "$inventory"
    while read -r device _ mounts; do
      if [[ -n $mounts ]]; then
        sudo umount --all-targets -- "$device"
      fi
    done <<< "$inventory"
    sudo dd "if=$ISO" "of=$DEV" bs=4M status=progress conv=fsync
    echo "Done. $DEV written with $(basename "$ISO"). You can remove it now."
    ;;
  *)
    echo "error: unsupported OS $OS" >&2
    exit 1
    ;;
esac

echo "Boot it via F12 on the Gigabyte board."
