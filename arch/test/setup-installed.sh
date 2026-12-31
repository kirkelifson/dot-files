#!/bin/bash
# Live guest only, immediately after the real installer verified /mnt. Never
# modify initramfs, boot options, LUKS slots or the partition table here.
set -euo pipefail
[[ -n ${CI:-} ]] && { echo 'VM setup must never run in CI.' >&2; exit 1; }
[[ $(systemd-detect-virt --vm) =~ ^(qemu|kvm)$ ]]
[[ $(lsblk -ndo SERIAL /dev/vda) == kit-disposable ]]
[[ $(</run/arch-kit.result) == 0 ]]
[[ $(findmnt -n -M /mnt -o FSTYPE) == btrfs ]]
[[ $(findmnt -n -M /mnt/home -o FSROOT) == /@home ]]
[[ $(findmnt -n -M /mnt/boot -o SOURCE) == /dev/vda1 ]]
[[ $(lsblk -ndo FSTYPE /dev/vda2) == crypto_LUKS ]]
[[ $(arch-chroot /mnt id -u vmtest) -ge 1000 ]]

# Copy only this run's public key. Root never needs remote access on the target.
install -d -m 700 /mnt/home/vmtest/.ssh
install -m 600 /root/.ssh/authorized_keys /mnt/home/vmtest/.ssh/authorized_keys
arch-chroot /mnt chown -R vmtest:vmtest /home/vmtest/.ssh
arch-chroot /mnt ssh-keygen -A
systemctl --root=/mnt enable sshd.service
sync
