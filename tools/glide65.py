"""The pictures on the way from square to square (src\\glide.asm): tables made in advance.

The camera is only ever in 6 places, so its rays, its floor and where monsters stand are
worked out here. A step back is a step forward seen from the old square with the places in
reverse, a step or turn to the left the same with the one to the right.
Places are in the base frame: r squares to the right and f ahead of the base square,
turned to the right by an angle. A square's key is (f + 4) * 16 + r + 8.
"""
import math

import numpy as np

import castlib as cl

PLACES = [(0, -2 / 3, 0), (0, -1 / 3, 0),                       # a step forward to the base square
          (-2 / 3, 0, 0), (-1 / 3, 0, 0),                       # one to the right, to the base square
          (0, 0, 30), (0, 0, 60)]                               # a turn to the right
MAXD = 3                                                        # the light reaches so far (`light`)
# heights of walls, in half lines of the picture (it has 64 of 2 lines each) above the middle:
# far ones from the 32 pixel textures, the others from the 64 pixel ones
FAR = list(range(2, 12))
NEAR = list(range(6, 33))
while NEAR[-1] < 150:
    NEAR.append(math.ceil(NEAR[-1] * 1.05))


def key(f, r):
    return (f + 4) * 16 + r + 8


def heights():
    """which row of the texture each of the picture's 64 rows shows: data, [start for row 0], [rows]"""
    data, start, rows = bytearray(), [0], [0]
    for size, hs in ((32, FAR), (64, NEAR)):
        for h in hs:
            first = max(0, 32 - h)
            start.append(len(data) - first)
            rows.append(min(32, h))
            data.extend(int((y - 32 + h + .5) * size / (2 * h)) for y in range(first, 64 - first))
    return data, start, rows


def camera(place):
    r0, f0, deg = place
    s, c = math.sin(math.radians(deg)), math.cos(math.radians(deg))
    return r0, f0, deg, s, c


def place_data(place):
    """squares [(key, distance)], rays [bytes], flat things on the floor, places for monsters"""
    r0, f0, deg, s, c = camera(place)

    def dist(f, r):
        return math.floor((f - f0) * c + (r - r0) * s + .5)
    ids, rays = {}, []
    for col in range(96):
        a = (2 * col + 1 - 96) / 64
        dr, df = s + a * c, c - a * s                           # one ahead: so much to the right and forward
        r, f, out = round(r0), math.floor(f0 + .5), bytearray()
        nr = (r + math.copysign(.5, dr) - r0) / dr if abs(dr) > 1e-9 else 1e9
        nf = (f + math.copysign(.5, df) - f0) / df if abs(df) > 1e-9 else 1e9
        while True:
            side = nr < nf
            z = nr if side else nf
            if side:
                r += 1 if dr > 0 else -1
                nr += 1 / abs(dr)
                u = f0 + z * df
                u = .5 - u if dr > 0 else u + .5                # u runs to the right on every face
            else:
                f += 1 if df > 0 else -1
                nf += 1 / abs(df)
                u = r0 + z * dr
                u = u + .5 if df > 0 else .5 - u
            u = int(u % 1 * 64)
            h = 16 / z
            shade = min(5, int(cl.band(z)) + (side if deg < 50 else not side))    # sides are darker
            if shade < 2:
                q, x = len(FAR) + 1 + min(range(len(NEAR)), key=lambda k: abs(NEAR[k] - h)), u + 64 * shade
            else:
                q, x = 1 + min(range(len(FAR)), key=lambda k: abs(FAR[k] - h)), u // 2 + 32 * (shade - 2)
            if dist(f, r) > MAXD:
                q = q if h < 11 else len(FAR) + 1 + min(range(len(NEAR)), key=lambda k: abs(NEAR[k] - h))
                out += bytes([255, q, 0])
                break
            out += bytes([ids.setdefault((f, r), len(ids)), q, x])
        rays.append(out)
    n = len(ids)
    rays = [bytes(n if k % 3 == 0 and v == 255 else v for k, v in enumerate(r)) for r in rays]
    squares = [(key(f, r), max(0, dist(f, r))) for f, r in ids]
    # a pit, plate or teleporter reaches H to all sides of a square's middle: for every 4 pixels
    # across its first row and the one after the last
    H, flat = .37, []
    for (f, r), i in ids.items():
        spans = []
        for col in range(48):
            a = (4 * col + 2 - 96) / 64
            dr, df = s + a * c, c - a * s
            z0, z1 = .5, 9
            for o, d, m in ((r0, dr, r), (f0, df, f)):
                if abs(d) < 1e-9:
                    if abs(o - m) > H:
                        z1 = 0
                    continue
                t = sorted(((m - H - o) / d, (m + H - o) / d))
                z0, z1 = max(z0, t[0]), min(z1, t[1])
            lo, hi = (int(round(16 / z1)), min(32, int(round(16 / z0)))) if z1 > z0 else (0, 0)
            spans.append((lo, hi) if hi > lo else None)
        seen = [k for k, v in enumerate(spans) if v]
        if seen:
            a, b = seen[0], seen[-1] + 1
            a, b = a & ~1, b + 1 & ~1                       # whole strips of 8 pixels; rows of the picture
            flat.append((i, a // 2, [(32 + v[0], 32 + v[1]) if v else (64, 0) for v in spans[a:b]]))
    # where a monster or item can stand, by the same rule as when standing still (1-3 squares
    # ahead, 1 to the side, the own square) from the old or the new place
    if deg:
        can = {(f, r) for f in (1, 2, 3) for r in (-1, 0, 1)} | {(f, r) for r in (1, 2, 3) for f in (-1, 0, 1)} | {(0, 0)}
    elif r0:
        can = {(f, r) for f in (1, 2, 3) for r in (-2, -1, 0, 1)} | {(0, 0), (0, -1)}
    else:
        can = {(f, r) for f in (0, 1, 2, 3) for r in (-1, 0, 1)} | {(-1, 0)}
    stand = []
    for f, r in can:
        z = (f - f0) * c + (r - r0) * s
        x = (r - r0) * c - (f - f0) * s
        if z < .55 or z > 3.8 or abs(x / z) > 2.2:
            continue
        stand.append((-z, bytes([key(f, r), max(0, dist(f, r)), int(round((96 + 64 * x / z) / 8)) & 255, int(round(64 + 32 / z)),
                                 min(64, int(round(32 / z))), 0 if z < .82 else 1 if z < 1.5 else 2 if z < 2.5 else 3])))
    return squares, rays, flat, [b for _, b in sorted(stand)]


def floor_picture(place, flat, entry_of):
    """128 x 192, as in castlib.flat_pictures"""
    r0, f0, deg, s, c = camera(place)
    S = 4
    yy, cc = np.meshgrid((np.arange(128 * S) + .5) / S, (np.arange(192 * S) + .5) / S, indexing='ij')
    z = 32 / np.abs(yy - 64)
    a = (cc - 96) / 64
    r, f = r0 + z * (s + a * c), f0 + z * (c - a * s)
    if deg > 45:                                                # (always the right way up for who looks at it)
        r, f = -f, r
    u, v = ((r + .5) % 1 * 64).astype(int) % 64, ((1 - (f + .5) % 1) * 64).astype(int) % 64
    val = np.where(yy < 64, flat['ceiling'][0].v[v, u], flat['floor'][0].v[v, u])
    val = val.reshape(128, S, 192, S).mean((1, 3))
    shade = cl.band(z[S // 2::S, S // 2::S])
    base, n = cl.RAMPS['floor']
    e = np.where(shade < 6, cl.ENTRY[np.minimum(shade, 5), base + np.clip((val * n).astype(int), 0, n - 1)], 0)
    return entry_of[e]


def build(flat, entry_of, planes, cells, remap):
    """-> floors [a block each], tables block, places [bytes with addresses relative to their start, offsets], asm tables"""
    floors = []
    for p in PLACES:
        pic = floor_picture(p, flat, entry_of)
        assert set(np.unique(pic)) <= {0, 6, 7, 8, 9}           # so planes 1 and 2 are the same
        pl = planes(pic, 4)
        assert (pl[1] == pl[2]).all()
        # without the two rows of characters at the horizon
        floors.append(b''.join(cells(np.concatenate([pl[k][:56], pl[k][72:]])) for k in (0, 1, 3)))
    # two pixels of 2 -> their bits in a plane's byte: [as they are, a shade brighter][pair][plane][pixels]
    t = bytearray()
    for m in (range(16), remap):
        for sh in (4, 0):
            for b in range(4):
                t.extend(((m[v >> 4] >> b & 1) * 12 | (m[v & 15] >> b & 1) * 3) << sh for v in range(256))
    data, start, rows = heights()
    places = []
    for p in PLACES:
        squares, rays, fl, stand = place_data(p)
        out, at = bytearray(192), {}
        for k, r in enumerate(rays):                            # (offsets, made addresses by build65.py)
            out[k], out[96 + k] = len(out) & 255, len(out) >> 8
            out += r
        at['sq'] = len(out)
        out += bytes([len(squares)]) + bytes(v for q in squares for v in q)
        at['fl'] = len(out)
        for i, first, spans in fl:
            out += bytes([i, first, len(spans) // 2]) + bytes(v for q in spans for v in q)
        out += b'\xff'
        at['mo'] = len(out)
        out += b''.join(stand) + b'\xff'
        places.append((out, at, len(squares)))
    return floors, bytes(t), data, start, rows, places
