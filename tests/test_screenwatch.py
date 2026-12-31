"""Exercise screenwatch in a private HOME, without a screen or VM."""
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parent.parent / 'bin' / 'screenwatch'


class ScreenwatchTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.cache = self.home / '.cache'
        self.stub('screencapture', 'exit 99')
        self.stub('open', 'exit 99')
        self.stub('magick', 'touch drawn')
        self.stub('tesseract', 'cat "$1"')

    def stub(self, name, body):
        path = self.home / name
        path.write_text('#!/bin/bash\nset -eu\n' + body + '\n')
        path.chmod(0o755)

    def sw(self, *args, **env):
        env.update(HOME=str(self.home), TMPDIR=str(self.home),
                   PATH=str(self.home) + os.pathsep + os.environ['PATH'])
        return subprocess.run([SCRIPT, *args], cwd=self.home, env=env,
                              capture_output=True, text=True, timeout=10)

    def test_wait_only_checks_fresh_successful_captures(self):
        self.stub('capture', '''
            echo "$SCREENWATCH_OUT" >> attempts
            case $(wc -l < attempts | tr -d ' ') in
                1) echo "$1" > "$SCREENWATCH_OUT"; exit 1 ;;
                2) exit 0 ;;
                3) echo "$1" > "$SCREENWATCH_OUT" ;;
            esac''')
        result = self.sw('wait', '-r[ead]y now', '--every', '1', '--timeout', '6',
                         '--', 'capture', 'Status: -R[EAD]Y NOW!')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('FOUND: -r[ead]y now', result.stdout)
        paths = (self.home / 'attempts').read_text().splitlines()
        self.assertEqual(len(paths), 3)
        self.assertTrue(all(not Path(p).exists() for p in paths))
        self.assertEqual(list(self.cache.iterdir()), [])

    def test_ocr_doubles_rgb_pixels_without_touching_the_source_or_its_neighbors(self):
        self.stub('tesseract', 'cp "$1" seen')
        row = b'\x0a\x23\x20\xff\x00\x80'
        expected = b'P6\n4 2\n255\n' + (row[:3] * 2 + row[3:] * 2) * 2
        neighbor = self.home / 'shot-2x.ppm'
        neighbor.write_bytes(b'keep')
        for name, header in [('frame', b'P6\n2 1\n255\n'),
                             ('shot.ppm', b'P6\r\n# comment\r\n2 1\r\n255\r\n'),
                             ('image.png', b'P6 2 # width\n1 255 ')]:
            with self.subTest(name=name):
                image = self.home / name
                image.write_bytes(header + row)
                result = self.sw('ocr', image)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(image.read_bytes(), header + row)
                self.assertEqual(neighbor.read_bytes(), b'keep')
                self.assertEqual((self.home / 'seen').read_bytes(), expected)
                self.assertEqual(list(self.cache.glob('*')), [])

    def test_malformed_ppm_fails_before_ocr(self):
        self.stub('tesseract', 'touch called')
        image = self.home / 'broken.ppm'
        for data in (b'P6', b'P6\n1 1\n255', b'P6\n0 1\n255\n',
                     b'P6\n1 1\n0\nabc', b'P6\n1 1\n255\nab', b'P6 # 1 1 255 abc',
                     b'P6\r\n1 1\r\n255\r\nab'):
            with self.subTest(data=data):
                image.write_bytes(data)
                result = self.sw('ocr', image)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('PPM', result.stderr)
                self.assertNotIn('Traceback', result.stderr)
                self.assertFalse((self.home / 'called').exists())
                self.assertEqual(list(self.cache.glob('*')), [])

    def test_locate_miss_does_not_draw_or_report_success(self):
        image = self.home / 'screen'
        image.write_text('no OCR rows')
        for command in ('where', 'highlight'):
            with self.subTest(command=command):
                result = self.sw(command, 'missing', image)
                self.assertEqual(result.returncode, 1)
                self.assertIn('not found', result.stdout)
                self.assertFalse((self.home / 'drawn').exists())
                self.assertEqual(list(self.cache.iterdir()), [])

    def test_highlight_does_not_overwrite_source_via_output_symlink(self):
        self.cache.mkdir()
        image = self.cache / 'frame'
        source = 'header\n5\t1\t1\t1\t1\t1\t20\t30\t60\t20\t98\tReady\n'
        image.write_text(source)
        output = self.cache / 'frame-highlighted.png'
        output.symlink_to(image)
        self.stub('magick', 'echo marked > "${!#}"')
        result = self.sw('highlight', 'ready', image)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output.read_text(), 'marked\n')
        self.assertEqual(image.read_text(), source)

    def test_live_highlights_the_matching_frame_at_original_scale(self):
        self.stub('uname', 'echo Darwin')
        self.stub('screencapture', '''
            [[ ${!#} == "$SCREENWATCH_OUT" ]]
            echo "$SCREENWATCH_OUT" >> shots
            cp fixture "$SCREENWATCH_OUT"''')
        self.stub('open', 'echo "$1" > opened')
        self.stub('magick', 'echo "$@" > draw; cp "$1" "${!#}"')
        self.stub('tesseract', '''
            if [[ ${!#} == tsv ]]; then cat rows; else echo Ready; fi''')
        (self.home / 'rows').write_text(
            'header\n1\t1\t0\t0\t0\t0\t0\t0\t200\t100\t-1\t\n'
            '5\t1\t1\t1\t1\t1\t20\t30\t60\t20\t98\tReady\n')
        image = self.home / 'fixture'
        image.write_bytes(b'P6 100 50 255\n' + b'abc' * 5000)
        result = self.sw('live', 'cmVhZHk=', '--b64', '--timeout', '4')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        shot, = (self.home / 'shots').read_text().splitlines()
        draw = (self.home / 'draw').read_text()
        self.assertTrue(draw.startswith(shot + ' '), draw)
        self.assertIn('rectangle 10,15 40,25', draw)
        out = self.cache / 'screenwatch-highlighted.png'
        self.assertEqual((self.home / 'opened').read_text().strip(), str(out))
        self.assertEqual(out.read_bytes(), image.read_bytes())
        self.assertEqual(list(self.cache.iterdir()), [out])
        where = self.sw('where', 'ready', image)
        self.assertEqual(where.returncode, 0, where.stderr)
        self.assertIn('box x=10 y=15 w=30 h=10', where.stdout)
        self.assertIn('(10% from left, 30% from top)', where.stdout)

    def test_live_timeout_returns_failure_and_cleans_up(self):
        result = self.sw('live', 'missing', '--timeout', '0')
        self.assertEqual(result.returncode, 1)
        self.assertIn('TIMEOUT', result.stderr)
        self.assertEqual(list(self.cache.iterdir()), [])

    @unittest.skipUnless(shutil.which('magick') and shutil.which('tesseract'),
                         'requires ImageMagick and Tesseract')
    def test_real_ocr_and_red_highlight_on_generated_frame(self):
        fonts = ('/System/Library/Fonts/Supplemental/Arial.ttf',
                 '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
                 '/usr/share/fonts/TTF/DejaVuSans.ttf')
        font = next((f for f in fonts if Path(f).is_file()), None)
        if not font:
            self.skipTest('no fixture font')
        for name in ('magick', 'tesseract'):
            (self.home / name).unlink()
        self.stub('uname', 'echo Darwin')
        self.stub('screencapture', 'cp fixture.ppm "$SCREENWATCH_OUT"')
        self.stub('open', 'test -s "$1"')
        env = dict(HOME=str(self.home), TMPDIR=str(self.home), PATH=os.environ['PATH'])
        subprocess.run(['magick', '-size', '640x160', 'xc:white', '-font', font,
                        '-pointsize', '52', '-gravity', 'center', '-annotate', '0',
                        'SYSTEM READY', '-depth', '8', 'fixture.ppm'],
                       env=env, cwd=self.home, check=True)
        result = self.sw('live', 'ready', '--timeout', '5', '--every', '1')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        out = self.cache / 'screenwatch-highlighted.png'
        histogram = subprocess.check_output(['magick', out, '-depth', '8', '-format',
                                             '%c', 'histogram:info:-'], env=env)
        self.assertIn(b'#FF0000', histogram.upper())
        self.assertEqual(list(self.cache.iterdir()), [out])

    def qmp_shot(self, out, fail=False):
        # A local Unix socket stands in for QEMU; no VM or network needed.
        sock = self.home / 'qmp'
        with socket.socket(socket.AF_UNIX) as server, ThreadPoolExecutor() as pool:
            server.bind(str(sock))
            server.listen(1)
            server.settimeout(5)
            shot = pool.submit(self.sw, 'shot', '--qmp', sock, SCREENWATCH_OUT=str(out))
            client, _ = server.accept()
            client.settimeout(5)
            with client, client.makefile('rb') as reader:
                client.sendall(b'{"QMP":{}}\n')
                self.assertEqual(json.loads(reader.readline())['execute'], 'qmp_capabilities')
                client.sendall(b'{"return":{}}\n')
                request = json.loads(reader.readline())
                self.assertEqual(request['execute'], 'screendump')
                if fail:
                    client.sendall(b'{"error":{"desc":"capture failed"}}\n')
                else:
                    path = Path(request['arguments']['filename'])
                    self.assertEqual(path.parent, self.home)
                    path.write_bytes(b'P6 1 1 255 abc')
                    client.sendall(b'{"return":{}}\n')
            return shot.result(), request['arguments']

    def test_qmp_writes_the_exact_requested_path(self):
        out = self.home / 'my frame'
        result, args = self.qmp_shot(out)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(args, {'filename': str(out), 'format': 'ppm'})
        self.assertEqual(out.read_bytes(), b'P6 1 1 255 abc')

    def test_qmp_capabilities_reply_is_not_capture_success(self):
        out = self.home / 'old.ppm'
        out.write_bytes(b'old')
        result, _ = self.qmp_shot(out, fail=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('capture failed', result.stderr)


if __name__ == '__main__':
    unittest.main()
