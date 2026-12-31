"""Exercise the SSH wrappers against a disposable local builder, never a server."""
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import unittest

REPO = Path(__file__).resolve().parent.parent


class RemoteTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.tmp = Path(temp.name)
        self.builder = self.tmp / 'builder'
        self.builder.mkdir()
        self.repo = self.tmp / 'source'
        (self.repo / 'bin/arch').mkdir(parents=True)
        for name in ['remote-iso', 'remote-vm-test']:
            shutil.copy(REPO / 'bin/arch' / name, self.repo / 'bin/arch')
        for name, body in {
                'ssh': '''[[ ${1:-} != -t ]] || shift
[[ ${1:-} != -o ]] || shift 2
[[ $1 == fake ]] || exit 42
shift
cd "$BUILDER"
printf '%s\\n' "$*" >> ../calls
exec bash -ec "$*"''',
                'scp': '''[[ $1 != -q ]] || shift
[[ $1 == fake:* ]] || exit 43
cp "$BUILDER/${1#fake:}" "$2"
if [[ ${CORRUPT:-} ]]; then printf bad >> "$2"; fi''',
                'sudo': '''[[ $1 == mkarchiso ]] || exit 44
exit 19''',
                }.items():
            cmd = self.tmp / name
            cmd.write_text('#!/bin/bash\nset -eu\n' + body + '\n')
            cmd.chmod(0o700)

    def invoke(self, *args, **extra):
        env = dict(os.environ, PATH=f"{self.tmp}:{os.environ['PATH']}", BUILDER=str(self.builder),
                   REMOTE_ISO_HOST='fake', REMOTE_ISO_DIR='artifacts')
        env.update(extra)
        return subprocess.run(['bash', 'bin/arch/remote-iso', *args], env=env, cwd=self.repo,
                              timeout=15, capture_output=True, text=True)

    def test_read_only_fetch_no_credentials_and_digest(self):
        remote = self.builder / 'artifacts/latest.iso'
        remote.parent.mkdir()
        self.assertNotEqual(self.invoke('--fetch').returncode, 0)
        remote.write_bytes(b'fixture image')
        self.assertNotEqual(self.invoke('--fetch', CORRUPT='1').returncode, 0)
        out = self.repo / 'arch/iso/out'
        self.assertFalse(list(out.glob('*.iso')))
        p = self.invoke('--fetch')
        self.assertEqual(p.returncode, 0, p.stderr)
        image, = out.glob('*.iso')
        self.assertEqual(image.read_bytes(), remote.read_bytes())
        calls = (self.tmp / 'calls').read_text()
        self.assertNotRegex(calls, 'sudo|rm |mkdir|tar |chmod|build-iso|credentials')

    def test_failed_native_build_cleans_only_its_run(self):
        # Exercise the real archive/prep path, but stop at a rejecting sudo stub.
        artifacts = self.builder / 'artifacts'
        artifacts.mkdir(mode=0o700)
        prior = artifacts / 'latest.iso'
        prior.write_bytes(b'previous good image')
        (self.repo / 'arch').mkdir()
        (self.repo / 'arch/snapshot.py').symlink_to(REPO / 'arch/snapshot.py')
        result = self.invoke('--build')
        self.assertEqual(result.returncode, 19, result.stderr)
        self.assertEqual(list(artifacts.iterdir()), [prior])
        self.assertEqual(prior.read_bytes(), b'previous good image')

    @unittest.skipIf(os.environ.get('CI'), 'local VM preparation only')
    def test_vm_profile_handoff_in_private_tree(self):
        archive = self.builder / 'tree.tar'
        with archive.open('wb') as f:
            subprocess.run(['python3', 'arch/snapshot.py', 'vm'], cwd=REPO, stdout=f, check=True)
        subprocess.run(['tar', '-xf', 'tree.tar', 'arch'], cwd=self.builder, check=True)
        result = subprocess.run(['bash', 'arch/build-iso.sh', '--prep-vm'], cwd=self.builder,
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        state = self.builder / 'arch/test/vm'
        self.assertTrue((state / 'tree.tar').is_file())
        self.assertTrue((state / 'key').is_file())
        self.assertEqual(state.stat().st_mode & 0o777, 0o700)
        self.assertFalse(any((self.builder / 'arch').rglob('user_credentials.json')))
        self.assertEqual((state / 'key.pub').read_bytes(),
                         (self.builder / 'arch/iso/airootfs/root/.ssh/authorized_keys').read_bytes())

    def test_manifest_keeps_edits_not_private_or_guest_state(self):
        for kind in ('iso', 'vm'):
            with tempfile.TemporaryFile() as buf:
                result = subprocess.run(['python3', 'arch/snapshot.py', kind], cwd=REPO, stdout=buf)
                self.assertEqual(result.returncode, 0)
                buf.seek(0)
                with tarfile.open(fileobj=buf) as tar:
                    names = set(tar.getnames())
                    self.assertEqual(tar.extractfile('arch/build-iso.sh').read(), (REPO / 'arch/build-iso.sh').read_bytes())
                    self.assertIn('arch/iso/airootfs/root/installer.py', names)
                    self.assertIn('arch/iso/airootfs/etc/ssh/sshd_config.d/10-live-keys.conf', names)
                    self.assertEqual('arch/test/run-vm-test.sh' in names, kind == 'vm')
                    self.assertFalse(any('user_credentials' in p or p.startswith(('arch/test/keys/',
                        '.git/', '.config/fish/local.fish', 'arch/iso/out/', 'arch/test/vm',
                        '.pi/agent/auth.json', 'arch/iso/airootfs/root/.ssh/')) for p in names if not p.endswith('.py')))
                    if kind == 'vm':
                        self.assertIn('packages/names.awk', names)
                        self.assertIn('install', names)

    def test_bad_path_rejected_before_contact(self):
        for path in ('..', '.', '/', "foo'", 'a/../b', 'a b'):
            with self.subTest(path=path):
                p = self.invoke('--fetch', REMOTE_ISO_DIR=path)
                self.assertNotEqual(p.returncode, 0)
                self.assertFalse((self.tmp / 'calls').exists())


if __name__ == '__main__':
    unittest.main()
