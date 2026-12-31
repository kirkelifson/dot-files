#!/usr/bin/env python3
"""waitfor.py — poll VM screendump + tesseract until text appears.

Usage: waitfor.py <substring> [timeout_seconds] [poll_interval]
Exit 0 when found (prints the OCR line), 1 on timeout.

The screendump is taken as raw PPM and upscaled 2x in pure python before
OCR: console fonts at 1x misread under some tesseract builds (m->n —
"Hostname" -> "Hostnane"), which silently broke anchor matching on some
builders. 2x nearest-neighbour fixes it with no PIL dependency.
"""
import subprocess, sys, time, os

text = sys.argv[1]
timeout = int(sys.argv[2]) if len(sys.argv) > 2 else 600
interval = int(sys.argv[3]) if len(sys.argv) > 3 else 15
os.chdir(os.path.dirname(os.path.abspath(__file__)))
shot = "shots/wait-now.ppm"


def upscale2x(path):
    """Nearest-neighbour 2x upscale of a binary P6 PPM. Returns new path."""
    with open(path, "rb") as f:
        data = f.read()
    # Header: P6\n<whitespace/comments>W H\n255\n<raw rgb>
    magic, rest = data.split(b"\n", 1)
    if magic.strip() != b"P6":
        return path  # not a raw PPM — hand the original to tesseract
    # skip comments/whitespace between header fields
    fields = []
    pos = 0
    while len(fields) < 3:
        while rest[pos:pos + 1].isspace():
            pos += 1
        if rest[pos:pos + 1] == b"#":
            pos = rest.index(b"\n", pos) + 1
            continue
        end = pos
        while not rest[end:end + 1].isspace():
            end += 1
        fields.append(rest[pos:end])
        pos = end
    pos += 1  # single whitespace after maxval
    w, h, maxval = int(fields[0]), int(fields[1]), int(fields[2])
    if maxval != 255:
        return path
    px = rest[pos:]
    if len(px) < w * h * 3:
        return path
    # double each row horizontally, then duplicate the rows
    rows = [px[y * w * 3:(y + 1) * w * 3] for y in range(h)]
    out_rows = []
    for row in rows:
        wide_row = b"".join(bytes([b, b]) for b in row)
        out_rows.append(wide_row + wide_row)
    up = magic + b"\n" + f"{w*2} {h*2}\n255\n".encode() + b"".join(out_rows)
    uppath = path.replace(".ppm", "-2x.ppm")
    with open(uppath, "wb") as f:
        f.write(up)
    return uppath


def ocr(path):
    up = upscale2x(path)
    return subprocess.run(["tesseract", up, "stdout", "--psm", "6"],
                          capture_output=True, text=True).stdout


deadline = time.time() + timeout
while time.time() < deadline:
    r = subprocess.run([sys.executable, "qmp.py", "shotppm", shot], capture_output=True, text=True)
    if "ok" not in (r.stdout + r.stderr):
        # VM may be wedged briefly (9p mounts wedge QEMU's main loop) — keep polling
        time.sleep(interval)
        continue
    low = ocr(shot).lower()
    if text.lower() in low:
        print("FOUND (somewhere on screen)")
        sys.exit(0)
    time.sleep(interval)
print(f"TIMEOUT waiting for {text!r} after {timeout}s")
sys.exit(1)
