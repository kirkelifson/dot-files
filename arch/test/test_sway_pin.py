"""Test pinning against an isolated Sway and real Wayland windows."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest


REPO = Path(__file__).resolve().parents[2]
PIN = REPO / "bin/arch/sway-pin"


def wait_for(probe):
    end = time.monotonic() + 5
    while time.monotonic() < end:
        if result := probe():
            return result
        time.sleep(0.05)
    raise AssertionError("timed out waiting for headless Sway state")


def views(node, workspace=None):
    if node["type"] == "workspace":
        workspace = node["name"]
    if node.get("pid"):
        yield workspace, node
    for child in node.get("nodes", []) + node.get("floating_nodes", []):
        yield from views(child, workspace)


@unittest.skipIf(os.environ.get("CI"), "local headless compositor test")
class PinTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        root = Path(tmp.name)
        env = {"PATH": "/usr/bin:/bin", "HOME": tmp.name, "XDG_RUNTIME_DIR": tmp.name,
               "WLR_BACKENDS": "headless", "WLR_HEADLESS_OUTPUTS": "1", "WLR_RENDERER": "pixman",
               "WLR_LIBINPUT_NO_DEVICES": "1", "XDG_CONFIG_HOME": tmp.name}
        config = root / "sway.conf"
        config.write_text("xwayland disable\noutput HEADLESS-1 mode 1600x1000 position 100 200\n"
                          "default_border pixel 2\ndefault_floating_border pixel 2\n"
                          "gaps inner 6\ngaps outer 2\n")
        with (root / "sway.log").open("w") as log:
            sway = subprocess.Popen(["sway", "-c", config], env=env, stdout=log, stderr=log)
        cls.addClassCleanup(cls.stop, sway)
        try:
            socket = wait_for(lambda: next(root.glob("sway-ipc.*.sock"), None))
            wayland = wait_for(lambda: next((p for p in root.glob("wayland-*") if p.is_socket()), None))
        except AssertionError as error:
            error.add_note((root / "sway.log").read_text())
            raise
        cls.env = {**env, "SWAYSOCK": str(socket), "WAYLAND_DISPLAY": wayland.name}
        assert socket.parent == root and socket.is_socket()
        outputs = cls.ipc("-t", "get_outputs")
        assert [o["name"] for o in outputs if o["active"]] == ["HEADLESS-1"], outputs
        assert cls.ipc("-t", "get_version")["loaded_config_file_name"] == str(config)

    @staticmethod
    def stop(proc):
        if proc.poll() is None:
            proc.terminate()
        proc.wait(timeout=5)

    @classmethod
    def ipc(cls, *args):
        res = subprocess.run(["swaymsg", "-s", cls.env["SWAYSOCK"], "-r", *args],
                             env=cls.env, capture_output=True, text=True, check=True, timeout=5)
        return json.loads(res.stdout)

    def windows(self):
        return {node["id"]: (ws, node) for ws, node in views(self.ipc("-t", "get_tree"))}

    def open(self, app):
        proc = subprocess.Popen(["foot", "-c", REPO / "arch/sway/foot.ini",
                                 "--app-id", app, "sleep", "60"], env=self.env,
                                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(self.stop, proc)
        return wait_for(lambda: next((node for _, node in self.windows().values()
                                      if node["app_id"] == app), None))

    def pin(self, *args):
        return subprocess.run([PIN, *args], env=self.env, stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=12)

    def test_floating_window_stays_where_it_was(self):
        self.ipc("workspace 1")
        cid = self.open("pin-floating")["id"]
        self.ipc(f"[con_id={cid}] floating enable, move absolute position 200 320")
        original = self.windows()[cid][1]
        self.assertEqual(original["type"], "floating_con")
        self.assertEqual(original["current_border_width"], 2)
        result = self.pin("--border-width", "8")
        self.assertEqual(result.returncode, 0, result.stderr)
        pinned = self.windows()[cid][1]
        self.assertTrue(pinned["sticky"])
        self.assertEqual(pinned["current_border_width"], 8)
        self.assertEqual(pinned["rect"], original["rect"])
        result = self.pin("unpin")
        self.assertEqual(result.returncode, 0, result.stderr)
        unpinned = self.windows()[cid][1]
        self.assertFalse(unpinned["sticky"])
        self.assertEqual(unpinned["rect"], original["rect"])
        self.assertEqual(unpinned["type"], "floating_con")
        self.assertEqual(unpinned["current_border_width"], 2)

    def test_original_keeps_its_frame_across_workspaces(self):
        self.ipc("workspace 2")
        self.open("pin-other-workspace")
        self.ipc("workspace 1")
        self.open("pin-neighbor")
        original = self.open("pin-probe")
        cid = original["id"]
        before = self.windows()
        self.assertEqual(before[cid][1]["type"], "con")

        result = self.pin("--border-width", "8")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(set(self.windows()), set(before), "pinning added or closed a window")
        for workspace in ("2", "3", "1"):
            self.ipc(f"workspace {workspace}")
            current = self.windows()
            self.assertEqual(set(current), set(before))
            ws, node = current[cid]
            self.assertEqual(ws, workspace)
            self.assertEqual(node["pid"], original["pid"])
            self.assertTrue(node["sticky"])
            self.assertEqual(node["type"], "floating_con")
            self.assertEqual(node["current_border_width"], 8)
            self.assertEqual(node["rect"], original["rect"])

        self.ipc(f"[con_id={cid}] focus")
        result = self.pin()
        self.assertEqual(result.returncode, 0, result.stderr)
        restored = self.windows()[cid][1]
        self.assertFalse(restored["sticky"])
        # Unpin puts a pre-pin tiled window back in the grid, own border.
        self.assertEqual(restored["type"], "con")
        self.assertEqual(restored["current_border_width"], 2)
        self.ipc("workspace 2")
        self.assertEqual(self.windows()[cid][0], "1")
        self.assertEqual(set(self.windows()), set(before))


if __name__ == "__main__":
    unittest.main()