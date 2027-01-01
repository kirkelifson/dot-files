#!/usr/bin/env python3
"""Read-only regression tests for the Waybar bar and its source menu."""
import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest
import wave
from datetime import datetime, timedelta, timezone
from unittest.mock import patch


script = Path(__file__).resolve().parents[2] / "bin" / "arch" / "waybar-media"
loader = importlib.machinery.SourceFileLoader("waybar_media", str(script))
spec = importlib.util.spec_from_loader(loader.name, loader)
assert spec is not None
media = importlib.util.module_from_spec(spec)
loader.exec_module(media)


def stream(index, app, title, corked=False):
    return {"index": index, "corked": corked,
            "properties": {"application.name": app, "media.name": title}}


def fake_probes(streams, mpris):
    def run(args, **_kwargs):
        if args[0] == "playerctl":
            fields = args[-1].count("\t") + 1
            out = "\n".join("\t".join(row[:fields]) for row in mpris)
        elif args[0] == "pactl":
            if "json" in args:
                out = json.dumps(streams)
            else:
                out = "\n".join(
                    f'Sink Input #{s["index"]}\nCorked: {"yes" if s["corked"] else "no"}\n'
                    f'application.name = "{s["properties"]["application.name"]}"\n'
                    f'media.name = "{s["properties"]["media.name"]}"' for s in streams)
        else:
            raise AssertionError(args)
        return subprocess.CompletedProcess(args, 0, out, "")
    return run


@unittest.skipIf(os.environ.get("CI"), "local desktop smoke tests only")
class MediaTests(unittest.TestCase):
    def test_launcher_provisions_and_cleans_up_a_private_control_socket(self):
        with tempfile.TemporaryDirectory(prefix="yt-") as tmp:
            root = Path(tmp)
            stub = root / "mpv"
            stub.write_text("#!/bin/sh\nprintf '%s\\n' \"$@\"\n"
                            "for arg do\n  case $arg in\n"
                            "    --input-ipc-server=*) dir=${arg#*=}; dir=${dir%/*};"
                            " test \"$(stat -c %a \"$dir\")\" = 700 || exit 1 ;;\n"
                            "  esac\ndone\n")
            stub.chmod(0o755)
            url = "https://www.youtube.com/watch?v=example"
            result = subprocess.run(
                ["bash", str(script.with_name("yt-menu")), url],
                env={**os.environ, "PATH": f"{root}:/usr/bin:/bin",
                     "XDG_RUNTIME_DIR": tmp, "XDG_CONFIG_HOME": str(root / "config")},
                check=True, text=True, capture_output=True,
            )
            args = result.stdout.splitlines()
            self.assertIn("--audio-client-name=yt-menu", args)
            self.assertIn(url, args)
            self.assertTrue(any(a.startswith(f"--input-ipc-server={root}/yt-menu.") for a in args))
            self.assertEqual(list(root.glob("yt-menu.*")), [])

    def test_named_playlist_argument_resolves_from_the_playlists_file(self):
        with tempfile.TemporaryDirectory(prefix="yt-") as tmp:
            root = Path(tmp)
            stub = root / "mpv"
            stub.write_text("#!/bin/sh\nprintf '%s\\n' \"$@\"\n")
            stub.chmod(0o755)
            cfg = root / "config" / "yt-menu"
            cfg.mkdir(parents=True)
            url = "https://www.youtube.com/playlist?list=PLexample"
            parked = "https://www.youtube.com/watch?v=parked00000"
            (cfg / "playlists").write_text(
                f"distraction {url}\n# parked {parked}\n")
            env = {**os.environ, "PATH": f"{root}:/usr/bin:/bin",
                   "XDG_RUNTIME_DIR": tmp, "XDG_CONFIG_HOME": str(root / "config")}
            # a name argument plays its entry even though the file has the
            # one-active-at-a-time rule: an explicit request beats it, and
            # parked entries count too
            for name, expected in (("distraction", url), ("parked", parked)):
                result = subprocess.run(
                    ["bash", str(script.with_name("yt-menu")), name],
                    env=env, check=True, text=True, capture_output=True,
                )
                args = result.stdout.splitlines()
                self.assertIn("--shuffle", args)
                self.assertIn(expected, args)

    def test_playlist_wins_over_browser_noise_with_radio_open(self):
        streams = [
            stream(1, "Firefox", "Release Notes for DSM| Synology Inc."),
            stream(2, "Firefox", "Contact us via LiveChat!"),
            stream(3, "Firefox", 'A social tab with "quotes" / X'),
            stream(4, "mpv", "SomaFM: Deep Space One - mpv", corked=True),
            stream(5, "mpv", "Example Artist - Example Song - mpv"),
        ]
        mpris = [("firefox", "Paused", "", 'A social tab with "quotes" / X', "")]
        with (patch.object(media.subprocess, "run", fake_probes(streams, mpris)),
              patch.object(media.somafm, "player_state", return_value=(True, True, 85, "")),
              patch.object(media.somafm, "read_current", return_value=("", 85))):
            payload, target = media.render(media.snapshot())
        self.assertEqual(payload["text"], "\uf04b Example Artist - Example Song")
        self.assertIsNone(target, "mpv without a control socket must not toggle Firefox")

    def test_browser_widget_is_not_a_source_in_either_probe(self):
        streams = [stream(1, "Firefox", "Release Notes for DSM| Synology Inc.")]
        mpris = [("firefox.instance_1", "Playing", "", "Release Notes for DSM", "")]
        with (patch.object(media.subprocess, "run", fake_probes(streams, mpris)),
              patch.object(media, "rinse_remembered", return_value=None),
              patch.object(media.somafm, "player_state", return_value=(False, False, 85, "")),
              patch.object(media.somafm, "read_current", return_value=("", 85))):
            self.assertEqual(media.snapshot(), [])

    def test_stream_fallback_does_not_send_controls_to_paused_browser(self):
        streams = [stream(1, "Firefox", '(42) Track with "quotes" - YouTube')]
        mpris = [("firefox.instance_1", "Paused", "", "Other Tab", "")]
        with (patch.object(media.subprocess, "run", fake_probes(streams, mpris)),
              patch.object(media.somafm, "player_state", return_value=(False, False, 85, "")),
              patch.object(media.somafm, "read_current", return_value=("", 85))):
            rows = media.snapshot()
        self.assertEqual(rows[0]["status"], "Paused")
        payload, target = media.render(rows)
        self.assertEqual(payload["text"], '\uf04b Track with "quotes"')
        self.assertNotIn("play/pause", payload["tooltip"])
        self.assertIsNone(target)

    def test_tier_rules_decide_every_stream_fallback(self):
        # Each rule keeps exactly what its docstring promises; pinned one by
        # one so a future chain-of-continue regression names the offender.
        rows = [media.source("strawberry", "Playing", "Song A", "mpris:strawberry")]
        paused = [media.source("strawberry", "Paused", "Song A", "mpris:strawberry")]
        playlists = [media.source("yt-menu.ABC", "Playing", "Playlist Song",
                                  "ipc:yt-menu.ABC")]

        # ownership: yt-menu / SomaFM-labeled / playlist-titled mpv are claimed
        self.assertTrue(media.stream_owned_by_better_tier("yt-menu", "anything", playlists))
        self.assertTrue(media.stream_owned_by_better_tier("mpv", "SomaFM: Deep Space One", []))
        self.assertTrue(media.stream_owned_by_better_tier("mpv", "Playlist Song", playlists))
        self.assertFalse(media.stream_owned_by_better_tier("firefox", "Some Tab", []))
        # pause protection: a same-app row never gains an uncontrolled stream double
        self.assertTrue(media.stream_matches_paused_mpris("strawberry", "song a", paused))
        self.assertFalse(media.stream_matches_paused_mpris("strawberry", "Other Song", paused))
        # metadata preference: Playing MPRIS outranks generic stream names, Firefox never
        self.assertTrue(media.app_has_playing_mpris("strawberry", rows))
        self.assertFalse(media.app_has_playing_mpris(
            "firefox", [media.source("firefox", "Playing", "Song A", None)]))

    def test_standalone_mpv_stream_outranks_playing_mpris(self):
        # A playlist started before the IPC socket existed still wins the bar
        # over a chromium tab's guess — and wins exact control (the unsafe
        # combination this ordering was written for).
        streams = [stream(9, "mpv", "Old Video - mpv")]
        mpris = [("chromium", "Playing", "", "Some Song", "")]
        with (patch.object(media.subprocess, "run", fake_probes(streams, mpris)),
              patch.object(media.somafm, "player_state", return_value=(False, False, 85, "")),
              patch.object(media.somafm, "read_current", return_value=("", 85))):
            rows = media.snapshot()
        self.assertEqual(rows[0]["track"], "Old Video")
        self.assertIsNone(rows[0]["target"], "pre-IPC mpv has no control socket")
        payload, target = media.render(rows)
        self.assertEqual(payload["class"], "playing")
        self.assertIsNone(target)

    @staticmethod
    def rinse_episodes(now):
        def slot(title, minutes_ago, length, slug, label):
            start = now - timedelta(minutes=minutes_ago)
            return {"title": title, "episodeTime": start.isoformat(),
                    "episodeLength": length,
                    "channel": [{"slug": slug, "title": label}]}
        return [
            slot("Nonstop - 16/12/2026 - 01:00", 67, 60, "kool", "Kool FM"),
            slot("Future Flavas with Profile - 16/12/2026 - 02:00", 7, 60,
                 "kool", "Kool FM"),
            slot("TRUTH - 16/12/2026 - 01:00", 67, 120, "swu", "SWU FM"),
        ]

    def test_rinse_title_tracks_the_schedule_change(self):
        # rinse.fm publishes the show title once at page load ("Nonstop …")
        # and never refreshes it; the bar must show the show airing NOW
        now = datetime.now(timezone.utc)
        streams = [stream(1, "Firefox", "SWU FM | Rinse FM")]
        mpris = [("firefox.instance_1", "Playing", "",
                  "Nonstop - 16/12/2026 - 01:00", "")]
        with (patch.object(media.subprocess, "run", fake_probes(streams, mpris)),
              patch.object(media, "rinse_episodes",
                           lambda date: self.rinse_episodes(now)),
              patch.object(media, "rinse_remember"),
              patch.object(media, "rinse_remembered", return_value=None),
              patch.object(media.somafm, "player_state",
                           return_value=(False, False, 85, "")),
              patch.object(media.somafm, "read_current", return_value=("", 85))):
            rows = media.snapshot()
        self.assertEqual(rows[0]["track"], "Kool FM: Future Flavas with Profile")
        self.assertTrue(rows[0]["target"].startswith("mpris:firefox"),
                        "the live session keeps its exact play/pause target")
        self.assertFalse(any(r["name"].startswith("firefox.stream") for r in rows),
                         "the player tab's stream row must not double the rinse row")

    def test_rinse_stream_without_media_session_is_resumable(self):
        # audio flowing but Firefox's media session is gone (stream stopped /
        # errored): the sticky rinse row stays and its play action reopens the
        # channel page instead of toggling nothing
        now = datetime.now(timezone.utc)
        streams = [stream(1, "Firefox", "SWU FM | Rinse FM")]
        with (patch.object(media.subprocess, "run", fake_probes(streams, [])),
              patch.object(media, "rinse_episodes",
                           lambda date: self.rinse_episodes(now)),
              patch.object(media, "rinse_remember"),
              patch.object(media, "rinse_remembered",
                           return_value={"slug": "kool", "label": "Kool FM",
                                         "show": "Future Flavas with Profile",
                                         "seen": time.time()}),
              patch.object(media.somafm, "player_state",
                           return_value=(False, False, 85, "")),
              patch.object(media.somafm, "read_current", return_value=("", 85))):
            rows = media.snapshot()
        rinse = [r for r in rows if r["name"] == "rinse"]
        self.assertEqual(len(rinse), 1)
        self.assertEqual(rinse[0]["status"], "Playing")
        self.assertEqual(rinse[0]["track"], "Kool FM: Future Flavas with Profile")
        self.assertEqual(rinse[0]["target"], "rinse:kool")
        self.assertFalse(any(r["name"].startswith("firefox.stream") for r in rows))

    def test_rinse_reopen_target_opens_the_channel_page(self):
        calls = []
        with patch.object(media, "command_output",
                          lambda args, **_kw: calls.append(args) or ""):
            media.click_toggle("rinse:kool")
        self.assertEqual(calls, [["xdg-open", "https://www.rinse.fm/channels/kool"]])

    @unittest.skipUnless(shutil.which("mpv"), "mpv not installed")
    def test_real_mpv_reports_track_changes_and_pauses_the_matching_player(self):
        # Use a private socket, null audio, and no video: never touch live playback.
        with tempfile.TemporaryDirectory(prefix="wb-") as tmp:
            runtime = Path(tmp)
            player = runtime / "yt-menu.TEST"
            player.mkdir()
            files = [runtime / "first song.wav", runtime / "second song.wav"]
            for path in files:
                with wave.open(str(path), "wb") as wav:
                    wav.setparams((1, 2, 8000, 0, "NONE", "not compressed"))
                    wav.writeframes(b"\0" * 16000 * 10)
            proc = subprocess.Popen([
                "mpv", "--no-config", "--no-terminal", "--no-video", "--ao=null",
                "--pause", "--input-ipc-server=" + str(player / "mpv.sock"),
                *map(str, files),
            ])
            try:
                with patch.object(media, "RUNTIME", runtime):
                    def wait_for(title, status):
                        rows = []
                        for _ in range(50):
                            rows = media.playlist_sources()
                            if (rows and rows[0]["track"] == title
                                    and rows[0]["status"] == status):
                                return rows[0]
                            time.sleep(0.02)
                        self.fail(f"Expected {title!r} ({status}), got {rows!r}")

                    row = wait_for(files[0].name, "Paused")
                    payload, target = media.render([row])
                    self.assertEqual(payload["class"], "paused")
                    self.assertEqual(target, "ipc:yt-menu.TEST")
                    media.click_toggle(target)
                    wait_for(files[0].name, "Playing")
                    media.mpv_request(player / "mpv.sock", ["playlist-next"])
                    wait_for(files[1].name, "Playing")
                    media.click_toggle(target)
                    wait_for(files[1].name, "Paused")
            finally:
                proc.terminate()
                proc.wait(timeout=3)
            with patch.object(media, "RUNTIME", runtime):
                self.assertEqual(media.playlist_sources(), [])


if __name__ == "__main__":
    unittest.main()
