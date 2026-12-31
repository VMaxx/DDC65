"""The pictures of a test on one sheet: sheet.py DIR [first last]"""
import glob, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from artfile import read_png, write_png
f = sorted(glob.glob(os.path.join(sys.argv[1], '[0-9][0-9].png')) + glob.glob(os.path.join(sys.argv[1], 'last.png')))
if len(sys.argv) > 3:
    f = f[int(sys.argv[2]):int(sys.argv[3]) + 1]
a = [np.array(read_png(p)[2], np.uint8)[24:440, 24:680, :3] for p in f]
a += [np.zeros_like(a[0])] * (-len(a) % 2)
write_png(os.path.join(sys.argv[1], 'sheet.png'), np.concatenate([np.concatenate(a[k:k + 2], 1) for k in range(0, len(a), 2)], 0))
print(len(f), 'pictures')
