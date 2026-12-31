"""Stream current tracked build inputs (or the VM's dotfiles) without Git/local state."""
import os
from pathlib import Path
import subprocess
import sys
import tarfile

ROOT = Path(__file__).resolve().parent.parent
ISO = ('arch/build-iso.sh', 'arch/archinstall/user_configuration.json', 'arch/ssh/authorized_keys')
# These new inputs also work before their first commit. Never walk the checkout.
LIVE = ('arch/iso/airootfs/root/installer.py', 'arch/iso/airootfs/etc/ssh/sshd_config.d/10-live-keys.conf')


def snapshot(mode):
    os.chdir(ROOT)
    files = set(subprocess.check_output(['git', 'ls-files', '-z']).decode().split('\0'))
    files.update(LIVE)
    if mode == 'vm':
        files.update(('packages/names.awk', 'arch/test/vm.py'))
    with tarfile.open(fileobj=sys.stdout.buffer, mode='w|') as archive:
        archive.add('arch', recursive=False)
        for name in sorted(files):
            if not name or name.endswith(('.md', '.example')) or name.startswith(('.github/', 'tests/', 'test_')):
                continue
            if mode == 'iso' and name not in ISO and not name.startswith('arch/iso/'):
                continue
            if ('user_credentials' in name or name.startswith(('arch/test/keys/', 'arch/test/vm/',
                    'arch/test/vm-share/', 'arch/test/shots/', 'arch/iso/out/', 'arch/iso/.pkg-cache/',
                    'arch/iso/airootfs/root/.ssh/', 'arch/iso/airootfs/root/archinstall-config/',
                    '.config/fish/local.fish', '.config/stock-quote/finnhub-key'))
                    or name.startswith('.pi/') and name not in ('.pi/agent/models.json', '.pi/agent/settings.json')):
                raise SystemExit(f'Refusing private or generated path in index: {name}')
            path = Path(name)
            if not path.is_symlink() and not path.exists():  # unstaged deletion
                continue
            if path.parent.resolve() != ROOT / path.parent or not (path.is_symlink() or path.is_file()):
                raise SystemExit(f'Missing or unexpected input: {name}')
            archive.add(name, recursive=False)


if __name__ == '__main__':
    if sys.argv[1:] not in (['iso'], ['vm']):
        sys.exit('usage: snapshot.py {iso|vm}')
    snapshot(sys.argv[1])
