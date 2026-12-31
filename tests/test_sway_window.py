"""Unit tests for bin/arch/sway-window's per-window tty resolution.

The interesting case: one terminal process owns every window it spawns
(ghostty = one pid for all windows), so window_for_tty must tiebreak
same-pid windows by the tty holder's cwd against window titles. /proc and
ps are monkeypatched — no live processes needed.
"""

import importlib.machinery
import importlib.util
import pathlib
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent


def load_module():
    loader = importlib.machinery.SourceFileLoader(
        "sway_window_under_test", str(REPO / "bin" / "arch" / "sway-window"))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


GHOSTTY_PID = 3049  # one process, two windows


def tree():
    """Two ghostty windows on different workspaces, one shared surface pid."""
    return {"type": "root", "nodes": [
        {"type": "output", "nodes": [
            {"type": "workspace", "num": 1, "nodes": [
                {"type": "con", "id": 9, "pid": GHOSTTY_PID,
                 "name": "tai . ~/dot-files", "app_id": "com.mitchellh.ghostty"},
            ]},
        ]},
        {"type": "output", "nodes": [
            {"type": "workspace", "num": 3, "nodes": [
                {"type": "con", "id": 50, "pid": GHOSTTY_PID,
                 "name": "hermes ~/s/preferredathlete", "app_id": "com.mitchellh.ghostty"},
                {"type": "con", "id": 60, "pid": 999, "name": "Firefox", "app_id": None},
            ]},
        ]},
    ]}


class WindowForTty(unittest.TestCase):
    def setUp(self):
        self.mod = load_module()

    def held_by(self, cwd):
        holder = 564081

        def fake_holds(pid, tty, depth=0):
            return holder if pid == GHOSTTY_PID else None

        return holder, fake_holds

    def tie(self, cwd):
        holder, fake = self.held_by(cwd)
        self.mod.holds_tty = fake
        self.mod._proc_cwd = lambda pid: cwd if pid == holder else None

    def test_single_match_returns_it(self):
        self.tie("/home/xtc/src/preferredathlete")
        # only the Firefox con is NOT the shared pid, and the Firefox pid
        # never holds the tty: both ghostty cons match → tiebreak decides.
        self.assertEqual(self.mod.window_for_tty(tree(), "/dev/pts/7"), (50, "hermes ~/s/preferredathlete", 3))

    def test_tiebreak_by_holder_cwd_dot_files(self):
        self.tie("/home/xtc/dot-files")
        self.assertEqual(self.mod.window_for_tty(tree(), "/dev/pts/7"), (9, "tai . ~/dot-files", 1))

    def test_no_discriminating_title_falls_back_to_first(self):
        self.tie("/opt/somewhere/else")
        self.assertEqual(self.mod.window_for_tty(tree(), "/dev/pts/7"), (9, "tai . ~/dot-files", 1))

    def test_unreadable_holder_cwd_falls_back_to_first(self):
        holder, fake = self.held_by(None)
        self.mod.holds_tty = fake
        self.mod._proc_cwd = lambda pid: None
        self.assertEqual(self.mod.window_for_tty(tree(), "/dev/pts/7"), (9, "tai . ~/dot-files", 1))

    def test_no_match(self):
        self.mod.holds_tty = lambda pid, tty, depth=0: None
        self.assertEqual(self.mod.window_for_tty(tree(), "/dev/pts/7"), (None, None, None))

    def test_workspace_num_carried_to_match(self):
        # window without its own ws number inherits the workspace node's
        self.tie("/home/xtc/src/preferredathlete")
        got = self.mod.window_for_tty(tree(), "/dev/pts/7")
        self.assertEqual(got[2], 3)

    def test_window_for_pid_still_first_match_on_shared_pid(self):
        # documented behavior: pid matching cannot discriminate; the wrapper
        # only reaches it for non-tty senders (see the SUGGESTIONS note).
        self.assertEqual(self.mod.window_for_pid(tree(), GHOSTTY_PID), (9, "tai . ~/dot-files", 1))


if __name__ == "__main__":
    unittest.main()
