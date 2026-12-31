"""Offline installer safety checks. No devices, credentials, network or guests."""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

REPO = Path(__file__).resolve().parent.parent
ARCH = REPO / 'arch'
LIVE = ARCH / 'iso/airootfs/root'


class ProfileTests(unittest.TestCase):
    def test_prep_from_clean_checkout_and_stale_profile(self):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Path(tmp)
            # Export only tracked inputs, no developer state, caches or credentials.
            files = subprocess.check_output(['git', 'ls-files', '-z', '--', 'arch/iso',
                                             'arch/archinstall/user_configuration.json',
                                             'arch/build-iso.sh'], cwd=REPO)
            for name in files.decode().split('\0'):
                if not name or 'user_credentials' in name:
                    continue
                dest = tree / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(REPO / name, dest, follow_symlinks=False)
            root = tree / 'arch/iso/airootfs/root'
            if (LIVE / 'installer.py').is_file():
                shutil.copy2(LIVE / 'installer.py', root)
            keys = tree / 'arch/ssh/authorized_keys'
            keys.parent.mkdir()
            keys.write_text('ssh-ed25519 fixture\n')
            config = root / 'archinstall-config'
            for stale in (False, True):
                if stale:
                    for parent in (tree / 'arch/archinstall', config):
                        (parent / 'user_credentials.json').write_text('not build input')
                p = subprocess.run(['bash', 'arch/build-iso.sh', '--prep-only'], cwd=tree,
                                   capture_output=True, text=True, timeout=10)
                self.assertEqual(p.returncode, 0, p.stderr)
                self.assertEqual([f.name for f in config.iterdir()], ['user_configuration.json'])
                cfg = json.loads((config / 'user_configuration.json').read_text())
                self.assertEqual(set(cfg['packages']), {'networkmanager', 'openssh', 'git'})
                self.assertNotIn('users', cfg)
                self.assertNotIn('encryption_password', cfg)
                self.assertEqual((root / '.ssh/authorized_keys').read_text(), keys.read_text())


class InstallerTests(unittest.TestCase):
    def setUp(self):
        self.assertTrue((LIVE / 'installer.py').is_file(), 'missing live disk and credential checks')
        spec = importlib.util.spec_from_file_location('installer', LIVE / 'installer.py')
        self.driver = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.driver)
        self.disk = dict(path='/dev/vda', type='disk', size=40 * 2**30, model='test', serial='one',
                         ro=False, mountpoints=[None], fstype=None, parttype=None, **{'maj:min': '1:1'})

    def test_only_unprotected_unused_whole_disks(self):
        d = self.driver
        self.assertEqual(d.target(self.disk, set()), '/dev/vda')
        with self.assertRaises(ValueError):
            d.target(self.disk, {'/dev/vda'})
        for changes in (dict(type='part'), dict(ro=True), dict(model='Samsung SSD 980 PRO 1TB'),
                        dict(mountpoints=['/']), dict(type=None), dict(size=0)):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                d.target(dict(self.disk, **changes), set())
        part = dict(self.disk, path='/dev/vda1', type='part', fstype='ext4')
        with self.subTest('ordinary unmounted partition'):
            self.assertEqual(d.target(dict(self.disk, children=[part]), set()), '/dev/vda')
        for changes in (dict(fstype='ntfs'), dict(fstype='NTFS'), dict(fstype='BiTlOcKeR'),
                        dict(mountpoints=['[SWAP]']), dict(type='crypt'), dict(fstype='iso9660'),
                        dict(ro=True), dict(type='disk'), dict(children=[dict(type='crypt')]),
                        dict(parttype='ebd0a0a2-b9e5-4433-87c0-68b6b72699c7')):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                d.target(dict(self.disk, children=[dict(part, **changes)]), set())
        with self.assertRaises(ValueError):
            d.target(dict(self.disk, children=[part]), {'/dev/vda1'})
        with patch.object(d.os.path, 'realpath', return_value='/dev/vda'):
            self.assertEqual(d.resolve('/dev/disk/by-id/example', [self.disk]), '/dev/vda')
        with patch.object(d.subprocess, 'check_output', return_value='{"blockdevices": []}'):
            with self.assertRaises(ValueError):
                d.inventory()

    def test_closed_luks_on_whole_disk_or_partition_is_not_a_wipe_target(self):
        for fs in ('crypto_LUKS', 'crypto_luks', 'CRYPTO_LUKS'):
            encrypted = dict(self.disk, fstype=fs)
            partition = dict(encrypted, path='/dev/vda1', type='part')
            for candidate in (encrypted, dict(self.disk, children=[partition])):
                with self.subTest(candidate=candidate), self.assertRaisesRegex(ValueError, 'LUKS'):
                    self.driver.target(candidate, set())

    def test_encrypted_gpt_type_blocks_wipe_without_a_filesystem_signature(self):
        part = dict(self.disk, path='/dev/vda1', type='part', fstype=None)
        for guid in ('CA7D7CCB-63ED-4C53-861C-1742536059CC',  # Linux LUKS
                     '7ffec5c9-2d00-49b7-8941-3ea10a5586b7'):  # plain dm-crypt
            disk = dict(self.disk, children=[dict(part, parttype=guid)])
            with self.subTest(guid=guid), self.assertRaisesRegex(ValueError, 'LUKS|dm-crypt'):
                self.driver.target(disk, set())

    def test_rechecks_disk_after_confirmation_before_install(self):
        d = self.driver
        # The selected disk acquired a LUKS signature between the two probes.
        changed = dict(self.disk, fstype='crypto_LUKS')
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'hostnames.txt').write_text('testbox\n')
            (root / 'archinstall-config').mkdir()
            shutil.copy(ARCH / 'archinstall/user_configuration.json', root / 'archinstall-config')
            with patch.object(d, 'ROOT', root), patch.object(d.sys.stdin, 'isatty', return_value=True), \
                    patch.object(Path, 'is_dir', return_value=True), patch.object(d, 'install') as install, \
                    patch.object(d, 'inventory', side_effect=[[self.disk], [changed]]), \
                    patch.object(d, 'secret', return_value='fixture'), contextlib.redirect_stdout(io.StringIO()), \
                    patch('builtins.input', side_effect=['', '', '/dev/vda', '/dev/vda', 'tester', '']):
                with self.assertRaisesRegex(ValueError, 'inventory changed'):
                    d.main()
                install.assert_not_called()

    def test_keeps_luks_on_root_and_sizes_in_mib(self):
        cfg = json.loads((ARCH / 'archinstall/user_configuration.json').read_text())
        self.driver.configure(cfg, self.disk, 'testbox')
        mod, = cfg['disk_config']['device_modifications']
        self.assertEqual(mod['device'], '/dev/vda')
        self.assertEqual(mod['partitions'][1]['size']['value'], 40 * 1024 - 1026)
        cfg['disk_encryption']['partitions'] = [mod['partitions'][0]['obj_id']]
        with self.assertRaises(ValueError):
            self.driver.configure(cfg, self.disk, 'testbox')

    def test_only_adjusts_keyboard_on_the_selected_encrypted_mounts(self):
        d = self.driver
        mapping = dict(path='/dev/dm-9', type='crypt', fstype='btrfs')
        root = dict(fstype='crypto_luks', children=[mapping])
        esp = dict(path='/dev/vda1', fstype='vfat')
        disk = dict(self.disk, children=[esp, root])
        with patch.object(d, 'inventory', return_value=[disk]), \
                patch.object(d, 'ensure_keyboard') as adjust, \
                patch.object(d.subprocess, 'check_output') as mounts, patch.object(Path, 'stat') as image:
            image.return_value.st_size = 1
            for sources in (['/dev/dm-8'], ['/dev/dm-9', '/dev/vdb1']):
                mounts.side_effect = sources
                with self.assertRaisesRegex(ValueError, 'mounts'):
                    d.verify_target('/dev/vda')
                adjust.assert_not_called()
            mounts.side_effect = ['/dev/dm-9', '/dev/vda1']
            d.verify_target('/dev/vda')
            adjust.assert_called_once_with(Path('/mnt/etc/mkinitcpio.conf'))

    def test_keyboard_precedes_autodetect_and_rebuild_must_succeed(self):
        with tempfile.TemporaryDirectory() as tmp:
            conf = Path(tmp) / 'mkinitcpio.conf'
            conf.write_text('# keyboard\nHOOKS=(base udev autodetect keymap block encrypt filesystems)\n')
            with patch.object(self.driver.subprocess, 'run', side_effect=subprocess.CalledProcessError(1, 'mkinitcpio')):
                with self.assertRaises(subprocess.CalledProcessError):
                    self.driver.ensure_keyboard(conf)
            self.assertIn('keyboard autodetect', conf.read_text())
            conf.write_text('HOOKS=(base udev filesystems)\n')
            with self.assertRaises(ValueError):
                self.driver.ensure_keyboard(conf)

    def test_credential_confirmation_and_no_fallback(self):
        d = self.driver
        with patch.object(d, 'getpass', side_effect=['', 'different', 'again', 'ok', 'ok']), \
             contextlib.redirect_stdout(io.StringIO()) as output:
            self.assertEqual(d.secret('example'), 'ok')
        self.assertNotIn('different', output.getvalue())
        with tempfile.TemporaryDirectory() as tmp, patch.object(d.subprocess, 'run') as run:
            def fail(args, **kwargs):
                data = Path(args[args.index('--creds') + 1])
                self.assertEqual(data.stat().st_mode & 0o777, 0o600)
                self.assertNotIn('fixture-only', str(args))
                raise subprocess.CalledProcessError(1, 'archinstall')
            run.side_effect = fail
            with self.assertRaises(subprocess.CalledProcessError):
                d.install({}, {'encryption_password': 'fixture-only'}, tmp)
            self.assertEqual(run.call_count, 1)
            self.assertEqual(list(Path(tmp).iterdir()), [])
