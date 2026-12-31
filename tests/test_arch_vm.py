"""Offline VM contract tests: no guest, credentials, device or network."""
import importlib.util
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

DIR = Path(__file__).resolve().parent.parent / 'arch/test'


def load(name):
    spec = importlib.util.spec_from_file_location(name, DIR / (name + '.py'))
    module = importlib.util.module_from_spec(spec)
    with patch.object(sys, 'path', [str(DIR), *sys.path]):
        spec.loader.exec_module(module)
    return module


class GuestContract(unittest.TestCase):
    def test_boot_requires_new_uuid(self):
        vm = load('vm')
        old = '4470aa38-2242-4012-b23f-2aca86ca8730'
        new = '06252cfd-b1df-42a0-a780-45a510909ef9'
        for value in ('', 'permission denied', old, old + '\n'):
            with self.assertRaises(ValueError):
                vm.boot_id(value, old)
        self.assertEqual(vm.boot_id(new + '\n', old), new)

    def test_post_needs_fresh_success_and_completion(self):
        vm = load('vm')
        ok = 'Done. Next: reboot\npost-install summary: 12 warn(s), 0 fail(s)'
        vm.check_post(ok)
        for log in ('', ok.splitlines()[1], ok.replace('0 fail', '1 fail'),
                    ok + '\npost-install summary: 2 warn(s), 3 fail(s)'):
            with self.assertRaises(ValueError):
                vm.check_post(log)

    def test_guest_exit_not_swallowed(self):
        vm = load('vm')
        vm.PORTS = {'8631': '50001'}
        for stage in ('prep-ssh', 'post-install', 'verify'):
            with self.subTest(stage=stage), patch.object(vm.subprocess, 'run', return_value=
                    subprocess.CompletedProcess(['ssh'], 7, stdout='stale successful summary', stderr='')):
                with self.assertRaises(subprocess.CalledProcessError):
                    vm.ssh('desktop', stage)

    def test_ssh_only_uses_current_guest_loopback_forwards(self):
        vm = load('vm')
        lines = ('TCP[HOST_FORWARD]  17 127.0.0.1 52002 10.0.2.15 22 0 0\r\n'
                 'TCP[HOST_FORWARD]  16 127.0.0.1 52001 10.0.2.15 8631 0 0')
        self.assertEqual(vm.forwarded_ports(lines), {'22': '52002', '8631': '52001'})
        for bad in ('', lines.splitlines()[0], lines.replace('127.0.0.1', '0.0.0.0')):
            with self.assertRaises(ValueError):
                vm.forwarded_ports(bad)

    def test_qmp_unknown_action_fails_before_connecting(self):
        qmp = load('qmp')
        with patch.object(sys, 'argv', ['qmp.py', 'no-such-action']), patch.object(qmp, 'QMP') as q:
            with self.assertRaises(SystemExit) as error:
                qmp.main()
            self.assertNotEqual(error.exception.code, 0)
            q.assert_not_called()

    def test_qmp_error_not_a_successful_command(self):
        qmp = load('qmp')
        q = qmp.QMP.__new__(qmp.QMP)
        from unittest.mock import Mock
        q.f = Mock()
        q.f.readline.return_value = '{"error":{"desc":"command failed"}}\n'
        q.s = Mock()
        with self.assertRaises(RuntimeError):
            q.cmd('system_reset')
        self.assertEqual(q.f.write.call_count, 1)


if __name__ == '__main__':
    unittest.main()
