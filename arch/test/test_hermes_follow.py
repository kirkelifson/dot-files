"""Test hermes-follow toast attribution without sending toasts or moving windows."""
import importlib.machinery
import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "sway/scripts/hermes-follow"
LOADER = importlib.machinery.SourceFileLoader("hermes_follow", str(SCRIPT))
SPEC = importlib.util.spec_from_loader(LOADER.name, LOADER)
assert SPEC is not None
follow = importlib.util.module_from_spec(SPEC)
LOADER.exec_module(follow)


@unittest.skipIf(os.environ.get("CI"), "local sway helper tests")
class HermesFollowTest(unittest.TestCase):
    def setUp(self):
        tmp = self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.object(follow, "STATEFILE", Path(tmp) / "state"))
        self.enterContext(patch.object(follow, "session_clients", return_value=["/dev/pts/987"]))
        self.enterContext(patch.object(follow, "sway_focused_id", return_value=10))
        self.focus = self.enterContext(patch.object(follow, "sway_focus"))
        self.enterContext(patch.object(follow, "poke_waybar"))
        self.sleep = self.enterContext(patch.object(follow.time, "sleep"))
        self.toasts = self.enterContext(patch.object(follow.subprocess, "run",
                                                     return_value=subprocess.CompletedProcess([], 0)))
        self.tree = self.enterContext(patch.object(follow, "sway_tree"))
        self.tty = self.enterContext(patch.object(follow.os, "readlink"))
        self.tty.return_value = "/dev/pts/987"

    @staticmethod
    def workspace(num):
        return {"type": "workspace", "num": num, "floating_nodes": [
            {"type": "con", "pid": 12345, "id": 22, "name": "terminal"},
        ]}

    def test_toasts_tag_target_and_recheck_after_workspace_move(self):
        self.tree.return_value = self.workspace(4)

        def move_during_grace(_seconds):
            self.tree.return_value = self.workspace(7)

        self.sleep.side_effect = move_during_grace
        follow.grace_focus("hermes-test")

        calls = [call.args[0] for call in self.toasts.call_args_list]
        self.assertEqual([cmd[-1] for cmd in calls], [
            "[w4] focus → hermes-test in 3s",
            "[w7] focus → terminal (hermes-test)",
        ])
        self.assertTrue(all(cmd[0] == "/usr/bin/notify-send" for cmd in calls))
        self.focus.assert_called_once_with(22)

    def test_detached_client_does_not_inherit_a_workspace_tag(self):
        follow.session_clients.return_value = []
        follow.grace_focus("hermes-test")

        (call,) = self.toasts.call_args_list
        self.assertEqual(call.args[0][0], "/usr/bin/notify-send")
        self.assertEqual(call.args[0][-1], "focus → hermes-test in 3s")
        self.focus.assert_not_called()


if __name__ == "__main__":
    unittest.main()
