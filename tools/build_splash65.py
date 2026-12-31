"""splash.jpg -> the C65's 320x200 picture in 64 of 4096 colours.

Writes gen\\splash65.bin (six bitplanes, 8192 bytes each), gen\\splash65.pal (64
reds, greens, blues) and gen\\splash65_preview.png. The "LOADING... PLEASE WAIT"
line is left black: the game writes there. Colour 0 is black and 31 is kept for
that text. Does nothing if they are newer than the picture and this file.
"""
import os
import subprocess
import sys
import tempfile

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from artfile import write_png                                   # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
GEN = os.path.join(ROOT, 'gen')
SRC = os.path.join(ROOT, 'splash.jpg')
OUTS = [os.path.join(GEN, n) for n in ('splash65.bin', 'splash65.pal', 'splash65_preview.png')]
W, H, TEXT = 320, 200, 31
newest = max(os.path.getmtime(p) for p in (SRC, os.path.abspath(__file__)))
if all(os.path.exists(p) and os.path.getmtime(p) > newest for p in OUTS):
    print('splash: up to date')
    sys.exit()


def load(path, box):
    """decode, crop and scale with .NET (no extra Python packages)"""
    tmp = os.path.join(tempfile.gettempdir(), 'ddc65_splash_%d.bmp' % os.getpid())
    x0, y0, x1, y1 = box
    ps = ("Add-Type -AssemblyName System.Drawing; $b=[Drawing.Bitmap]::new('%s'); "
          "$c=[Drawing.Bitmap]::new(%d,%d,[Drawing.Imaging.PixelFormat]::Format24bppRgb); "
          "$g=[Drawing.Graphics]::FromImage($c); $g.InterpolationMode='HighQualityBicubic'; "
          "$g.PixelOffsetMode='HighQuality'; $sx=$b.Width/1152; $sy=$b.Height/864; "
          "$g.DrawImage($b,[Drawing.Rectangle]::new(0,0,%d,%d),[single](%d*$sx),[single](%d*$sy),"
          "[single](%d*$sx),[single](%d*$sy),[Drawing.GraphicsUnit]::Pixel); "
          "$c.Save('%s',[Drawing.Imaging.ImageFormat]::Bmp)"
          % (path, W, H, W, H, x0, y0, x1 - x0, y1 - y0, tmp))
    subprocess.run(['powershell', '-NoProfile', '-Command', ps], check=True)
    d = open(tmp, 'rb').read()
    os.remove(tmp)
    off = int.from_bytes(d[10:14], 'little')
    return np.frombuffer(d, np.uint8, W * 3 * H, off).reshape(H, W, 3)[::-1, :, ::-1].astype(np.float64)


BOX = (40, 40, 1112, 826)               # inside the picture's frame
img = load(SRC, BOX)
row = round((287 - BOX[1]) * H / (BOX[3] - BOX[1])) // 8 + 1    # the character row of the text
ty0, ty1 = [round((y - BOX[1]) * H / (BOX[3] - BOX[1])) for y in (269, 305)]
img[ty0:max(ty1, row * 8 + 8), 60:260] = 0
px = img.reshape(-1, 3)
rng = np.random.default_rng(1)
wt = np.array([0.8, 1.2, 0.6])
cent = np.unique(np.round(px / 17), axis=0)
cent = cent[rng.permutation(len(cent))][:62] * 17
sample = px[rng.permutation(len(px))[:20000]]
for _ in range(25):
    near = ((sample[:, None] * wt - cent[None] * wt) ** 2).sum(-1).argmin(1)
    n = np.bincount(near, minlength=len(cent))
    s = np.stack([np.bincount(near, sample[:, k], len(cent)) for k in range(3)], 1)
    cent = np.where(n[:, None] > 0, s / np.maximum(n, 1)[:, None], cent)
pal = np.round(np.concatenate([[[0, 0, 0]], cent[:30], [[119, 221, 255]], cent[30:]]) / 17).astype(int)
pal = np.vstack([pal, np.zeros((64 - len(pal), 3), int)])
rgb = pal * 17.0
use = np.array([k for k in range(64) if k != TEXT])
work, idx = img.copy(), np.zeros((H, W), np.uint8)
for y in range(H):
    for x in range(W):
        p = work[y, x]
        k = use[(((p - rgb[use]) * wt) ** 2).sum(1).argmin()]
        idx[y, x] = k
        e = (p - rgb[k]) * .75
        if x + 1 < W:
            work[y, x + 1] += e * 7 / 16
        if y + 1 < H:
            if x:
                work[y + 1, x - 1] += e * 3 / 16
            work[y + 1, x] += e * 5 / 16
            if x + 1 < W:
                work[y + 1, x + 1] += e / 16
idx[ty0:max(ty1, row * 8 + 8), 60:260] = 0
out = b''
for p in range(6):
    b = np.packbits(idx >> p & 1, axis=1)
    out += b.reshape(H // 8, 8, W // 8).transpose(0, 2, 1).tobytes().ljust(8192, b'\0')
open(OUTS[0], 'wb').write(out)
open(OUTS[1], 'wb').write(pal.T.astype(np.uint8).tobytes())
write_png(OUTS[2], (pal * 17).astype(np.uint8)[idx])
print('splash: text on character row %d' % row)
open(os.path.join(GEN, 'splash65.asm'), 'w').write('SPL_ROW = %d                      ; character row for its text\n' % row)
