"""Hermes launched from a display-less shell must use the opted-in Sway seat only."""
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which('fish'), 'fish is not installed')
class HermesSwayTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        home = Path(tmp.name)
        config = home / '.config'
        self.opt_in = config / 'systemd/user/hermes-gateway.service.d/cua-wayland.conf'
        self.opt_in.parent.mkdir(parents=True)
        self.opt_in.touch()
        (config / 'fish').mkdir()
        for name in ('config.fish', 'functions'):
            (config / 'fish' / name).symlink_to(REPO / '.config/fish' / name)
        (home / 'bin').symlink_to(REPO / 'bin')
        self.env = dict(HOME=str(home), XDG_RUNTIME_DIR=str(home),
                        PATH=f'{home}:/usr/bin:/bin', XDG_SESSION_TYPE='tty')
        for name, body in {
            'systemctl': 'case "$2" in\n'
                         'is-active) exit "${INACTIVE:-0}" ;;\n'
                         'show-environment) echo WAYLAND_DISPLAY=wayland-7 ;;\n'
                         '*) exit 1 ;; esac',
            'hermes': 'echo "$WAYLAND_DISPLAY:$CUA_DRIVER_RS_ENABLE_WAYLAND:$DISPLAY:$*"',
        }.items():
            stub = home / name
            stub.write_text('#!/bin/sh\n' + body + '\n')
            stub.chmod(0o755)
        self.display = home / 'wayland-7'
        sock = socket.socket(socket.AF_UNIX)
        self.addCleanup(sock.close)
        sock.bind(str(self.display))

    def run_fish(self, cmd='hermes computer-use doctor', **env):
        return subprocess.check_output([shutil.which('fish'), '-c', cmd], text=True,
                                       env={**self.env, **env}).strip()

    def test_displayless_fish(self):
        self.assertEqual(self.run_fish('hermes computer-use doctor; test -z "$WAYLAND_DISPLAY"'),
                         'wayland-7:1::computer-use doctor')

    def test_tai_launcher(self):
        self.assertEqual(self.run_fish('tai-hermes'), 'wayland-7:1::')

    def test_preserve_explicit_targets_and_opt_out(self):
        self.assertEqual(self.run_fish('hermes', DISPLAY=':42'), ':::42:')
        self.assertEqual(self.run_fish('hermes', WAYLAND_DISPLAY='wayland-5'), 'wayland-5:1::')
        self.assertEqual(self.run_fish('hermes', CUA_DRIVER_RS_ENABLE_WAYLAND='0'), ':0::')

    def test_no_fallback_without_active_opted_in_socket(self):
        self.assertEqual(self.run_fish('hermes', INACTIVE='1'), ':::')
        self.display.unlink()
        self.display.touch()
        self.assertEqual(self.run_fish('hermes'), ':::')

    def test_no_opt_in(self):
        self.opt_in.unlink()
        self.assertEqual(self.run_fish('hermes'), ':::')


if __name__ == '__main__':
    unittest.main()
