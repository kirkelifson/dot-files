"""Console-only Arch install. Nothing is written to a disk before confirmation."""
from getpass import getpass, GetPassWarning
import json
import os
from pathlib import Path
import random
import re
import shlex
import subprocess
import sys
import tempfile
import warnings

ROOT = Path(__file__).parent
MIB = 1024 ** 2
ENCRYPTED_TYPES = {
    'ca7d7ccb-63ed-4c53-861c-1742536059cc',  # Linux LUKS
    '7ffec5c9-2d00-49b7-8941-3ea10a5586b7',  # Linux plain dm-crypt
}
WINDOWS_TYPES = {
    'ebd0a0a2-b9e5-4433-87c0-68b6b72699c7',  # Microsoft basic data
    'e3c9e316-0b5c-4db8-817d-f92df00215ae',  # reserved
    'de94bba4-06d1-4d40-a16a-bfd50179d6ac',  # recovery
}


def inventory():
    columns = 'PATH,TYPE,MAJ:MIN,SIZE,MODEL,SERIAL,RO,FSTYPE,MOUNTPOINTS,PARTTYPE'
    data = subprocess.check_output(['lsblk', '--json', '--bytes', '--tree', '-o', columns])
    disks = [d for d in json.loads(data)['blockdevices'] if d['type'] == 'disk']
    if not disks or len({d['path'] for d in disks}) != len(disks):
        raise ValueError('Missing or ambiguous disk inventory')
    return disks


def resolve(name, disks):
    path = os.path.realpath(name)
    if not name.startswith('/dev/') or path not in {d['path'] for d in disks}:
        raise ValueError(f'Not an inventoried whole disk: {name}')
    return path


def target(disk, protected):
    if disk['type'] != 'disk' or disk['size'] < 20 * 1024 * MIB or not disk['maj:min']:
        raise ValueError('Need an identifiable whole disk of at least 20 GiB')
    if re.search(r'980\s*pro', disk['model'] or '', re.I):
        raise ValueError('Reserved Windows model')
    for device in [disk, *disk.get('children', [])]:
        if device['path'] in protected or device['ro'] not in (False, 0):
            raise ValueError('Protected or read-only disk')
        # Direct partitions are normal. Anything below a partition (or a
        # direct mapping instead of a partition) means the disk is in use.
        if any(device['mountpoints']) or (device is not disk and
                                          (device['type'] != 'part' or device.get('children'))):
            raise ValueError('Mounted, mapped or otherwise busy disk')
        fs = (device['fstype'] or '').lower()
        parttype = (device['parttype'] or '').lower()
        # A detached header can leave the GPT type as the only warning.
        if fs == 'crypto_luks' or parttype in ENCRYPTED_TYPES:
            raise ValueError('Existing LUKS or dm-crypt volume')
        if fs in {'ntfs', 'ntfs3', 'bitlocker', 'iso9660'} or parttype in WINDOWS_TYPES:
            raise ValueError('Windows partition or installation media')
    return disk['path']


def choose_disk():
    disks = inventory()
    for disk in disks:
        print(disk['path'], disk['model'], disk['serial'], disk['size'] // 2**30, 'GiB')
    protected = {resolve(p, disks) for p in input('Disks to PROTECT (space separated; Enter = none): ').split()}
    for disk in disks:
        try:
            print('Eligible:', target(disk, protected))
        except ValueError as exc:
            print('Refused:', disk['path'], exc)
    name = input('Type the device to wipe (whole disk or by-id path): ').strip()
    path = resolve(name, disks)
    disk = next(d for d in disks if d['path'] == path)
    target(disk, protected)
    print(f"WIPE {name} ({path}): {disk['model']} / {disk['serial']} / {disk['size'] // 2**30} GiB")
    if input('Retype the device path exactly: ') != name:
        raise ValueError('Confirmation did not match')
    return disk, name, protected


def configure(cfg, disk, hostname):
    mod, = cfg['disk_config']['device_modifications']
    esp, root = mod['partitions']
    encryption = cfg['disk_encryption']
    if (not mod['wipe'] or esp['mountpoint'] != '/boot' or root['fs_type'] != 'btrfs'
            or not root['obj_id'] or root['obj_id'] == esp['obj_id']
            or encryption['encryption_type'] != 'luks' or encryption['partitions'] != [root['obj_id']]):
        raise ValueError('Expected one ESP and a LUKS-encrypted btrfs root')
    cfg['hostname'] = hostname
    mod['device'] = disk['path']
    esp['start'].update(value=1, unit='MiB')
    esp['size'].update(value=1024, unit='MiB')
    root['start'].update(value=1025, unit='MiB')
    root['size'].update(value=disk['size'] // MIB - 1026, unit='MiB')  # leave 1 MiB for GPT


def secret(label):
    while True:
        value = getpass(f'{label}: ')
        if value and value == getpass(f'Confirm {label}: '):
            return value
        print('Empty or mismatched input. Try again.')


def install(cfg, credentials, runtime='/run'):
    with tempfile.TemporaryDirectory(prefix='arch-kit-', dir=runtime) as tmp:
        config = Path(tmp) / 'config.json'
        config.write_text(json.dumps(cfg))
        creds = Path(tmp) / 'credentials.json'
        with open(os.open(creds, os.O_EXCL | os.O_CREAT | os.O_WRONLY, 0o600), 'w') as out:
            json.dump(credentials, out)
        subprocess.run(['archinstall', '--config', str(config), '--creds', str(creds), '--silent'], check=True)


def adjust_keyboard(conf):
    # Ahead of autodetect: include keyboard drivers even if the install used
    # another keyboard. Read only the active array, not mkinitcpio's examples.
    content = conf.read_text()
    matches = list(re.finditer(r'^[ \t]*HOOKS=\(([^()\n]*)\)[ \t]*(?:#.*)?$', content, re.M))
    if len(matches) != 1:
        raise ValueError('Cannot identify the active mkinitcpio hooks')
    hooks = shlex.split(matches[0][1])
    if not {'encrypt', 'sd-encrypt'}.intersection(hooks):
        raise ValueError('Missing initramfs encryption hook')
    updated = [h for h in hooks if h != 'keyboard']
    before = next(i for i, h in enumerate(updated) if h in ('autodetect', 'keymap', 'sd-vconsole', 'encrypt', 'sd-encrypt'))
    updated.insert(before, 'keyboard')
    if updated != hooks:
        start, end = matches[0].span(1)
        conf.write_text(content[:start] + shlex.join(updated) + content[end:])
    return updated != hooks


def ensure_keyboard(conf):
    if adjust_keyboard(conf):
        subprocess.run(['arch-chroot', '/mnt', 'mkinitcpio', '-P'], check=True)


def verify_target(path):
    # An archinstall validation error can return zero before partitioning.
    def source(mount):
        dev = subprocess.check_output(['findmnt', '-n', '--nofsroot', '-o', 'SOURCE', '-M', mount], text=True)
        return os.path.realpath(dev.strip())

    disk = next(d for d in inventory() if d['path'] == path)
    parts = disk['children']
    esp = [p['path'] for p in parts if p['fstype'] == 'vfat']
    roots = [os.path.realpath(m['path']) for p in parts if (p['fstype'] or '').lower() == 'crypto_luks'
             for m in p.get('children', []) if m['type'] == 'crypt' and m['fstype'] == 'btrfs']
    if roots != [source('/mnt')] or esp != [source('/mnt/boot')]:
        raise ValueError('Installed mounts do not match the selected encrypted target')
    ensure_keyboard(Path('/mnt/etc/mkinitcpio.conf'))
    if not Path('/mnt/boot/initramfs-linux.img').stat().st_size:
        raise ValueError('Missing initramfs')


def main():
    if not sys.stdin.isatty() or not Path('/sys/firmware/efi').is_dir():
        raise ValueError('Use the live UEFI console')
    warnings.simplefilter('error', GetPassWarning)  # never fall back to echoing secrets
    names = (ROOT / 'hostnames.txt').read_text().splitlines()
    suggestion = random.choice([s for s in names if s and not s.startswith('#')])
    hostname = input(f'Hostname for the new system [{suggestion}]: ').lower() or suggestion
    if not re.fullmatch(r'[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?', hostname):
        raise ValueError('Invalid hostname')
    disk, name, protected = choose_disk()
    cfg = json.loads((ROOT / 'archinstall-config/user_configuration.json').read_text())
    configure(cfg, disk, hostname)
    user = input('Desktop username: ')
    if user == 'root' or not re.fullmatch('[a-z_][a-z0-9_-]{0,30}', user):
        raise ValueError('Invalid desktop username')
    credentials = {'users': [{'username': user, 'sudo': True, '!password': secret('Login password')}],
                   'encryption_password': secret('LUKS passphrase')}
    if input(f"Press Enter to start wiping {disk['path']} or Ctrl+C to cancel: "):
        raise ValueError('Cancelled')
    devices = inventory()
    path = resolve(name, devices)
    fresh = next(d for d in devices if d['path'] == path)
    if fresh != disk or target(fresh, protected) != disk['path']:
        raise ValueError('Disk inventory changed; start again')
    print('Installing; see /var/log/archinstall/install.log on the live system.', flush=True)
    install(cfg, credentials)
    del credentials
    verify_target(path)
    os.sync()
    print('Encrypted root, ESP and initramfs checked. Remove the USB and reboot to test unlock.')


if __name__ == '__main__':
    try:
        main()
    except (KeyboardInterrupt, EOFError):
        sys.exit('Cancelled.')
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f'Installation stopped: {error}')
