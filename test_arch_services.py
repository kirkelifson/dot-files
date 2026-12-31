"""Exercise Arch setup and verifier sections offline, without an installed guest."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent
POST = (ROOT / 'arch/post-install.sh').read_text()


def section(script, start, end):
    return script[script.index(start):script.index(end, script.index(start))]


class ArchServices(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.tools = self.home / 'tools'
        self.tools.mkdir()
        # Do not put the real sudo, systemctl, git or provisioning tools on PATH.
        for tool in 'awk basename cat cmp cut dirname grep head ls mktemp python3 sed tr'.split():
            (self.tools / tool).symlink_to(shutil.which(tool))

    def run_bash(self, script, *args, status=0, stdin='', **env):
        script = script.replace('/home/$TARGET_USER', '$HOME')
        result = subprocess.run([shutil.which('bash'), '-c', script, 'fixture', *args],
                                env=dict(PATH=str(self.tools), HOME=str(self.home),
                                         TMPDIR=str(self.home), USER='tester', TARGET_USER='tester',
                                         VIRT='kvm', **env), cwd=self.home,
                                capture_output=True, text=True, input=stdin)
        log = result.stdout + result.stderr
        self.assertEqual(result.returncode, status, log)
        return log

    def test_keyboard_rebuilt_even_when_fallback_exists(self):
        script = POST.split('[[ $EUID')[0] + f'TREE="{ROOT}"\n' + '''
            mkinitcpio() { echo "rebuild $*"; return "${MK_RC:-0}"; }
        ''' + section(POST, 'step "Fallback initramfs', 'step "Boot order:')
        script = script.replace('/etc/mkinitcpio.d/', './').replace('/etc/mkinitcpio.conf', './hooks').replace('/boot/', './')
        conf = self.home / 'hooks'
        (self.home / 'linux.preset').write_text("PRESETS=('default' 'fallback')\n")
        (self.home / 'initramfs-linux-fallback.img').write_text('previous')
        conf.write_text('# keyboard\nHOOKS=(base udev autodetect encrypt filesystems) # keyboard\n')
        self.assertIn('rebuild -P', self.run_bash(script))
        self.assertIn('keyboard autodetect', conf.read_text())
        conf.write_text('HOOKS=(base udev sd-encrypt filesystems)\n')
        self.run_bash(script, MK_RC='1', status=1)
        self.assertIn('keyboard sd-encrypt', conf.read_text())
        conf.write_text('# HOOKS=(keyboard)\nHOOKS=(base udev filesystems)\n')
        self.run_bash(script, status=1)
