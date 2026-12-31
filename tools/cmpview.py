"""How many pixels of the 3D view differ between the pictures of two bench.sh runs: cmpview.py OLD NEW"""
import glob, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from artfile import read_png
B = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'build')
for r in '123':
    for a in sorted(glob.glob(os.path.join(B, '%s_%s' % (sys.argv[1], r), '[0-9][0-9].png'))):
        b = os.path.join(B, '%s_%s' % (sys.argv[2], r), os.path.basename(a))
        x, y = (np.array(read_png(f)[2], int)[:, :, :3] for f in (a, b))
        d = (abs(x - y).max(2) > 24)[32:288, 32:416]
        print(r, os.path.basename(a), d.sum(), '' if not d.any() else 'x %d-%d y %d-%d' % (
            np.where(d.any(0))[0][0] // 2, np.where(d.any(0))[0][-1] // 2, np.where(d.any(1))[0][0] // 2, np.where(d.any(1))[0][-1] // 2))
