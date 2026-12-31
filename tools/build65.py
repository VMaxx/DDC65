"""The C65's pictures, tables and music, from the same art as the X16 version.

  gen\\banks.bin / banks.txt   what goes in the RAM expansion and in bank 1
  gen\\view.asm                small tables and where everything is

All RAM is counted in 8K blocks of the C65's first megabyte (64 = $80000, the
start of the 512K expansion). See src\\c65.inc for the whole memory map.

Colours, as the 64 the six bitplanes can show:
   0-15  the 3D view (planes 0-3): black, 5 wall, 4 floor, 6 for doors etc.
  16-31  the text: the C64's colours (plane 4)
  32-63  monsters and items (plane 5), dark to light
"""
import os
import re
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_art as ba                                                            # noqa: E402
import castlib as cl                                                              # noqa: E402
import glide65                                                                    # noqa: E402
from artfile import ITEM_BOX, MON_BOX, is_boss, item_files, load, monster_files, write_png    # noqa: E402
from midi2sid import convert                                                      # noqa: E402
from walls import FIXED, load_all                                                 # noqa: E402

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
GEN = os.path.join(ROOT, 'gen')
BLK = 8192

# ------------------------------------------------------------- memory blocks
VT_BANK, TAB_BANK, RAY_BANK, MUS_BANK = 9, 10, 11, 12       # in the C65's own bank 1
FACE_BANK, TEX_BANK, MIP_BANK, BGP_BANK, BGC_BANK, ALT_BANK, ALTP_BANK, PAL_BANK, ART_BANK = 64, 68, 72, 76, 78, 80, 83, 86, 88
STRIP_BANK, STRIP_END = 105, 111
GTAB_BANK, GPOS_BANK, GFLOOR_BANK, COPY_BANK = 111, 112, 113, 119           # for the glide (glide65.py)
TREE = 0xa400                                               # the trees, in the first of these
assert BGP_BANK // 8 == (BGP_BANK + 1) // 8                 # (the DMA stays in a 64K bank)
LEV_BANK = 123                                              # 121 test keys, 122 the saved game
BACK_BANK = 124
ART_END = STRIP_BANK
blocks = {}                                                 # block number -> bytes
used = {}                                                   # how many of them


def put(bank, data, limit):
    assert len(data) <= limit * BLK, 'blocks %d-: %d bytes too many' % (bank, len(data) - limit * BLK)
    for k in range(0, len(data), BLK):
        blocks[bank + k // BLK] = bytes(data[k:k + BLK]).ljust(BLK, b'\0')
        used[bank + k // BLK] = len(data[k:k + BLK])


def tuck(data):
    """into the end of a block that has room -> block, offset"""
    b = min((b for b in used if used[b] + len(data) <= BLK), key=lambda b: BLK - used[b])
    at = used[b]
    blocks[b] = blocks[b][:at] + bytes(data) + bytes(BLK - at - len(data))
    used[b] += len(data)
    return b, at


# ------------------------------------------------------------ the view's 16 colours
WALL, FLOOR = (.13, .27, .50, .80, 1.22), (.09, .20, .42, .85)          # brightness of their steps
OTHER = [(56, 34, 16), (134, 88, 44), (138, 142, 156), (226, 170, 62), (190, 44, 34), (78, 158, 222)]


def lut():
    """[shade][colour of walls.py] -> 0-15"""
    t = np.zeros((cl.SHADES, 32), np.uint8)
    lb = ba.lab(np.array([(0, 0, 0)] + OTHER))
    stone = ba.lab(np.array([[120 * b] * 3 for b in WALL]))         # greys can also be the wall's stone
    for s in range(cl.SHADES):
        for c in range(32):
            f = cl.FULL_LIGHT[s]
            if c < 18:
                k, n, steps, first = (c, 10, WALL, 1) if c < 10 else (c - 10, 8, FLOOR, 6)
                b = (.14 + 1.28 * (k + .3) / n) * f
                if b >= steps[0] * .55:
                    t[s, c] = first + np.abs(np.sqrt(steps) - np.sqrt(b)).argmin()
            else:
                lc = ba.lab(np.array(FIXED[c]) * f)
                d, g = ((lb - lc) ** 2).sum(1), ((stone - lc) ** 2).sum(1)
                k = d.argmin()
                t[s, c] = 1 + g.argmin() if c in (23, 24, 25, 31) and g.min() < d.min() else 0 if k == 0 else 9 + k
    return t


LUT = lut()
INV = np.zeros(256, np.uint8)                               # palette entry of the X16 -> 0-15
for _s in range(cl.SHADES):
    for _c in range(32):
        INV[cl.entry(_s, _c)] = LUT[_s, _c]


def fade(b, dark):
    """how much of brightness b is left: far (dark) steps go first"""
    f = [cl.FADE[dark][s] / cl.FULL_LIGHT[s] for s in range(cl.SHADES)]
    return np.interp(b, cl.FULL_LIGHT[::-1], f[::-1])


def palette(tint, dark, art):
    wall, floor = np.array(cl.TINT[tint >> 4], float), np.array(cl.TINT[tint & 15], float) * .72
    if tint & 15 in (11, 12):
        floor = np.array((138, 117, 92)) * (.62 if tint & 15 == 11 else .72)
    rgb = [(0, 0, 0)] + [wall * b * fade(b, dark) for b in WALL] + [floor * b * fade(b, dark) for b in FLOOR]
    rgb += [np.array(c) * cl.FADE[dark][0] for c in OTHER]
    pal = [cl.steps(np.array(c, float) / 17) for c in rgb]
    pal += [(c >> 8, c >> 4 & 15, c & 15) for c in cl.C64]
    pal += [cl.steps(np.array(c, float) * cl.FADE[dark][0] / 17) for c in art]
    a = np.array(pal, np.uint8).T                           # 64 reds, greens, blues
    return a.tobytes().ljust(256, b'\0')


def planes(ix, n):
    """h x w of colours -> n planes, h x w/8 bytes each"""
    return [np.packbits(ix >> p & 1, axis=1) for p in range(n)]


def cells(b):
    """h x w bytes -> as the VIC reads them, 8 lines of a character at a time"""
    h, w = b.shape
    return b.reshape(h // 8, 8, w).transpose(0, 2, 1).tobytes()


asm = ['; generated by build65.py\n']


def tab(name, vals, fmt='$%02x'):
    vals = list(vals)
    asm.append(name + '\n' + ''.join('        .byte %s\n' % ','.join(fmt % int(v) for v in vals[k:k + 16])
                                     for k in range(0, len(vals), 16)))


# ------------------------------------------------------------------- 3D view
def ray_hits():
    return [[tuple(r[k:k + 3]) for k in range(0, len(r), 3)] for r in map(bytes, cl.rays())]


def faces(shades_of, on):
    """Each texture on the square straight ahead, ready for the bitplanes: strips 4-19 of the view,
    64 lines (each is shown twice) of plane 0, 1, 2, 3. Its pixels are all two wide: they are stored
    once, so a byte has two strips"""
    rays, out = ray_hits(), bytearray()
    cols = [r[0] for r in rays[32:160]]
    assert all(c == 5 and cl.HALF[q] == 64 and x < 64 for c, q, x in cols)
    # beside it, past an empty square, are the edges of its neighbours
    assert all(r[:2] == [r[0], (4, cols[0][1], cols[96 + k][2])] and r[0][0] == 0 for k, r in enumerate(rays[:32]))
    assert all(r[:2] == [r[0], (6, cols[0][1], cols[k][2])] and r[0][0] == 2 for k, r in enumerate(rays[160:]))
    assert all(x > 63 for r in rays for c, q, x in r if q > cl.NMIP and c not in (4, 5, 6)), 'shade 0 elsewhere'
    for t in shades_of:
        assert [x for _, _, x in cols] == [k // 2 for k in range(128)]
        p = planes(t[0], 4)
        for s in range(8):
            for k in range(4):
                out += p[k][:, s].tobytes()
    put(FACE_BANK, out, 4)
    # which columns of an open door have no opening
    tab('nd_solid', np.packbits(on.all(0)[[x for _, _, x in cols]]))


def strips(wall, base, vt, lo):
    """Every strip of 8 columns that plain walls, nothing and darkness can make, ready for
    the bitplanes, and for each strip a tree of questions to find the right one:
    node: square, where to go for a wall, where for darkness; for nothing: the next node.
    Where to go: an address, or (high byte 0) the number of a finished strip"""
    rays, depth = ray_hits(), {}
    for d, w in enumerate(cl.WIDE):
        for _ in range(2 * w + 1):
            depth[len(depth)] = d
    depth[cl.GEND] = 99
    leaves, pics, nodes, roots = {}, [], bytearray(), []

    def column(c, hit):
        dark, q, x = hit
        col, n = base[:, c].copy(), min(64, cl.HALF[q])
        if dark:
            col[64 - n:64 + n] = 0
        else:
            t, u = (wall[2 + x // 32], x % 32) if q <= cl.NMIP else (wall[x // 64], x % 64)
            for y in range(64 - n, 64 + n):
                col[y] = t[vt[lo[q] - 0x2000 + y], u]
        return col, n

    def leaf(s, hits):
        if (s, hits) not in leaves:
            cs = [column(s * 8 + k, h) for k, h in enumerate(hits)]
            top = (64 - max(n for _, n in cs)) // 8
            p = planes(np.array([c for c, _ in cs]).T, 4)
            leaves[s, hits] = len(pics)
            pics.append((top, bytes(n for _, n in cs) + b''.join(a[top * 8:128 - top * 8, 0].tobytes() for a in p)))
        return leaves[s, hits]

    def walk(s, col, k, state, lights, hits):
        """writes the nodes from crossing k of column col on -> where they are"""
        while True:
            if col == 8:
                return leaf(s, hits)
            c, q, x = rays[s * 8 + col][k]
            v = state.get(c)
            if v is None:
                break
            if v == 0:
                k += 1
            else:
                hits += ((v == 2, q, x),)
                col, k = col + 1, 0
        at = len(nodes)
        nodes.extend([c] + [255] * 4)
        lit, unlit = [n for n in lights if n >= depth[c]], [n for n in lights if n < depth[c]]
        if lit:                                             # (what follows a node is its 'nothing')
            here = len(nodes)
            g = walk(s, col, k + 1, {**state, c: 0}, lit, hits)
            if g < 256:                                     # no more questions: the end of a ray is always dark
                nodes.extend([cl.GEND, 255, 255, g, 0])
                g = TREE + here
            assert g == TREE + at + 5
            if c != (4 if s < 4 else 5 if s < 20 else 6) or q != near:      # (those are faces)
                g = walk(s, col + 1, 0, {**state, c: 1}, lit, hits + ((False, q, x),))
                nodes[at + 1:at + 3] = g.to_bytes(2, 'little')
        if unlit:
            g = walk(s, col + 1, 0, {**state, c: 2}, unlit, hits + ((True, q, x),))
            nodes[at + 3:at + 5] = g.to_bytes(2, 'little')
        return TREE + at

    near = rays[96][0][1]
    for s in range(24):                                     # (a wall straight ahead is one of the faces)
        roots.append(walk(s, 0, 0, {}, [1, 2, 3], ()))
    assert len(pics) <= 256 and len(nodes) <= BLK - 1024
    data, where = bytearray(1024) + nodes, []
    for top, p in pics:
        if len(data) % BLK + len(p) > BLK:
            data.extend(b'\0' * (-len(data) % BLK))
        where.append((STRIP_BANK + len(data) // BLK, len(data) % BLK, top))
        data += p
    for k, (b, a, top) in enumerate(where):
        data[k], data[256 + k], data[512 + k], data[768 + k] = b, a & 255, 0x20 + (a >> 8), top
    put(STRIP_BANK, data, STRIP_END - STRIP_BANK)
    tab('tree_lo', [r & 255 for r in roots])
    tab('tree_hi', [r >> 8 for r in roots])
    print('ready-made strips: %d, trees %d bytes, %d bytes in all' % (len(pics), len(nodes), len(data)))


def view():
    tex, flat = load_all()
    names = [n for n, _ in tex]
    on = tex[cl.OPEN][1].on
    on2 = on.reshape(32, 2, 32, 2).sum((1, 3)) >= 2
    big, small, near = bytearray(), bytearray(), []
    shades_of = []                                          # [texture][shade] colours, h x w
    for k, (_, t) in enumerate(tex):
        for size, shades, out in ((64, (0, 1), big), (32, (2, 3, 4, 5), small)):
            c = t.colours(size)
            if size == 64:
                shades_of.append([])
            for s in shades:
                e = np.where(c < 32, LUT[s][np.minimum(c, 31)], 0).astype(np.uint8)
                if k == cl.OPEN:                            # 0 is its opening
                    e = np.where(on if size == 64 else on2, np.maximum(e, 1), 0).astype(np.uint8)
                shades_of[k].append(e)
                if (size, s) != (64, 0):                    # (shade 0 is only seen close up: faces)
                    out.extend((e * 17).T.tobytes())        # column by column, the colour in both nibbles
    for bank, data in ((TEX_BANK, big), (MIP_BANK, small)):             # two textures in a byte
        if len(data) % BLK:
            data.extend(b'\0' * 4096)
        m = np.frombuffer(bytes(data), np.uint8).reshape(-1, 2, 4096)
        put(bank, (m[:, 0] & 0xf0 | m[:, 1] & 15).tobytes(), 4)
    pics, _ = cl.flat_pictures(flat)
    base = INV[pics[0]]
    put(BGC_BANK, (base[:, :96] * 16 + base[:, 96:]).astype(np.uint8).T.tobytes(), 2)     # (left and right half)
    put(BGP_BANK, b''.join(cells(p) for p in planes(base, 4)), 2)
    alt = [INV[p] for p in pics[1:]]                        # pit, plate, teleporter twice, on every square
    put(ALT_BANK, b''.join((alt[k] * 16 + alt[k + 1]).astype(np.uint8).T.tobytes() for k in (0, 2)), 3)
    put(ALTP_BANK, b''.join(p[:, s].tobytes() for a in alt for pl in [planes(a, 4)] for s in range(24) for p in pl), 3)
    # how the lines of a wall that is 2n high fall on its texture
    vt, at, lo = bytearray(), {}, []
    for q, n in enumerate(cl.HALF):
        if not n:
            lo.append(0x2000)
            continue
        size = 32 if q <= cl.NMIP else 64
        m = n & ~1 if n > 64 else n
        if (size, m) not in at:
            at[size, m] = len(vt)
            vt.extend(int((y + .5) * size / (2 * m)) for y in range(max(0, m - 64), min(2 * m, m + 64)))
        lo.append(0x2000 + at[size, m] - max(0, 64 - n))
    put(VT_BANK, vt, 1)
    global glides
    m = np.zeros((16, 16), int)                             # shade 1 -> what it mostly is in shade 0
    for _, t in tex:
        c = np.minimum(t.colours(64), 31)
        np.add.at(m, (LUT[1][c], LUT[0][c]), 1)
    glides = glide65.build(flat, INV, planes, cells, [int(r.argmax()) if r.any() else k for k, r in enumerate(m)])
    faces(shades_of, on)
    strips(shades_of[0], base, vt, lo)
    # two pixels -> their bits in a plane's byte: [pair of the 4][plane][pixels]
    t = bytearray()
    for j in range(4):
        for p in range(4):
            t.extend(((v >> 4 >> p & 1) << 7 | (v >> p & 1) << 6) >> 2 * j for v in range(256))
    # the auto-map's tiles: for each tile and colour in use 5 planes of 8 bytes
    src = open(os.path.join(GEN, 'geom_map.asm')).read()
    px = np.array([int(x, 16) for x in re.findall(r'\$([0-9a-f]{2})\b', src)], np.uint8).reshape(16, 8, 8)
    low = open(os.path.join(GEN, 'geom_low.asm')).read()
    kinds, cols = ([int(x, 16) for x in re.findall(r'\$([0-9a-f]{2})', re.search(n + r'\s+\.byte ([^\n]+)', low).group(1))]
                   for n in ('mm_type_tile', 'mm_color'))
    combos = [0] + sorted({k | c << 4 for k, c in zip(kinds, cols)} | {12 + d | 1 << 4 for d in range(4)})
    index = bytearray(256)
    tiles = bytearray()
    for n, c in enumerate(combos):
        index[c] = n
        a = px[c & 15]
        ix = np.where(a == 0, 0, np.where(a == 3, 16 + (c >> 4), 16 + (a >> 4)))
        tiles += b''.join(p.tobytes() for p in planes(ix, 5))
    assert len(combos) <= 32
    asm.append('MMIDX = $3000\nMMPIC = $3100\n')
    put(TAB_BANK, bytes(t) + bytes(index) + bytes(tiles), 1)
    assert len(t) == 4096 and len(tiles) <= 0x500
    ray, rl = bytearray(), []
    for r in cl.rays():
        rl.append(0xa000 + len(ray))
        ray.extend(r)
    put(RAY_BANK, ray, 1)
    asm.append('CGDEPTH = %d\nGEND = %d\nNMIP = %d\nOPEN_TEX = %d\n' % (cl.DEPTH, cl.GEND, cl.NMIP, cl.OPEN))
    tab('cg_wide', cl.WIDE)
    tab('cg_kind', cl.KIND)
    tab('ray_lo', [v & 255 for v in rl])
    tab('ray_hi', [v >> 8 for v in rl])
    tab('q_half', [min(64, n) for n in cl.HALF])
    tab('q_lo', [v & 255 for v in lo])
    tab('q_hi', [v >> 8 for v in lo])
    tab('open64', np.where(on.all(0), 0, 5))
    tab('open32', np.where(on2.all(0), 0, 5))
    for name, sh in (('face_l', 4), ('face_r', 0)):         # half a byte of a face -> its pixels, two wide
        asm.append('        .align 256\n')
        tab(name, [sum((v >> sh >> b & 1) * 3 << 2 * b for b in range(4)) for v in range(256)])
    tab('tex_move', [int(0x80 + k in cl.MOVES or 0x80 + k in cl.MOVES.values()) for k in range(len(names))] + [0] * 0)
    print('view: %d textures, rays %d bytes, scaling %d bytes' % (len(names), len(ray), len(vt)))
    return base


# --------------------------------------------------------- monsters and items
def art():
    pics = []                                               # (rgb, on, below: lines under the box's floor)
    nm = len(monster_files())
    boss = None
    extra = []
    for kind, files, boxes, height in (('monster', monster_files(), MON_BOX, 64), ('item', item_files(), ITEM_BOX, 32)):
        for num, (name, path) in enumerate(files):
            if kind == 'monster' and is_boss(path):
                boss = num
                v = ba.boss_pictures(path)
                views, extra = [v[0], v[1], v[4], v[5]], [v[2], v[3]]
                light, drop = (1, 1, .74, .50), (4, 4, 2, 1.5)
            else:
                views, light, drop = load(path, boxes, height), ba.LIGHT[kind], (0,) * 4
            for v, k, d in zip(views, light, drop):
                pics.append((np.clip(v[..., :3] * k, 0, 255), v[..., 3] >= 128, d))
    pics += [(v[..., :3].astype(float), v[..., 3] >= 128, 4) for v in extra]
    hist = {}
    for rgb, on, _ in pics:
        q = np.round(rgb[on] / 17).astype(int)
        for c, n in zip(*np.unique(q[:, 0] << 8 | q[:, 1] << 4 | q[:, 2], return_counts=True)):
            hist[int(c)] = hist.get(int(c), 0) + int(n)
    own = [(0, 0, 0)] + ba.choose(hist, [(0, 0, 0), (255, 255, 255)], 30) + [(255, 255, 255)]
    own = sorted(own, key=lambda c: ba.lab(c)[0])
    vl = ba.lab(np.array(own))
    data, table = bytearray(), []
    prev = []
    for rgb, on, drop in pics:
        h, w = on.shape
        d = ((ba.lab(rgb)[:, :, None] - vl[None, None]) ** 2).sum(3)
        ix = np.where(on, d.argmin(2), 0).astype(np.uint8)
        if w % 16:                                          # its middle on a byte's edge
            pad = (16 - w % 16) // 2
            ix, on = (np.pad(a, ((0, 0), (pad, pad))) for a in (ix, on))
            w = on.shape[1]
        ys = np.where(on.any(1))[0]
        y0, y1 = ys[0], ys[-1] + 1
        mask, pl = np.packbits(on, axis=1), planes(ix, 5)
        xs = np.where(mask.any(0))[0]
        x0, x1 = xs[0], xs[-1] + 1
        part = bytearray()
        for x in range(x0, x1):                             # 8 pixels wide: lines to skip, count, mask, 5 planes
            o = np.where(mask[y0:y1, x])[0]
            a, n = (o[0], o[-1] + 1 - o[0]) if len(o) else (0, 0)
            part += bytes([a, n])
            for b in [mask] + pl:
                part += b[y0 + a:y0 + a + n, x].tobytes()
        if len(data) % BLK + len(part) > BLK:
            data.extend(b'\0' * (-len(data) % BLK))
        table.append((ART_BANK + len(data) // BLK, 0x2000 + len(data) % BLK, x1 - x0, (x0 - w // 16) & 255,
                      int(h - y0 - drop) & 255))
        data.extend(part)
        prev.append(np.where(on, ix, 0))
    put(ART_BANK, data, ART_END - ART_BANK)
    asm.append('; pictures: 4 a monster (near, attack, 2 away, 3 away), 4 an item (own square, 1, 2, 3\n'
               '; away), 2 more of the boss\'s attack. pic_w, pic_x in bytes; pic_t: top edge above the floor\n'
               'PIC_ITEM = %d\nPIC_BOSS = %d\nPIC_BOSS2 = %d\n' % (nm * 4, 255 if boss is None else boss * 4, len(table) - len(extra)))
    for label, f in (('pic_bank', lambda t: t[0]), ('pic_lo', lambda t: t[1] & 255), ('pic_hi', lambda t: t[1] >> 8),
                     ('pic_w', lambda t: t[2]), ('pic_x', lambda t: t[3]), ('pic_t', lambda t: t[4])):
        tab(label, [f(t) for t in table])
    rows = []
    for k in range(0, nm * 4, 4):
        rows.append(np.concatenate([np.pad(p, ((96 - p.shape[0], 0), (0, 96 - p.shape[1]))) for p in prev[k:k + 4]], 1))
    write_png(os.path.join(GEN, 'art65_preview.png'), np.array(own, np.uint8)[np.concatenate(rows, 0)])
    print('pictures: %d, %d bytes in %d of %d blocks' % (len(table), len(data), -(-len(data) // BLK), ART_END - ART_BANK))
    return own


def palettes(own):
    text = open(os.path.join(GEN, 'levels.asm')).read()
    tints = [int(v, 16) for v in re.findall(r'\$([0-9a-f]{2})', re.search(
        r'^lv_tint\s+\.byte ([$0-9a-f,]+)', text, re.M).group(1))]
    looks = sorted(set(tints))
    put(PAL_BANK, b''.join(palette(t, d, own) for t in looks for d in range(cl.DARKS)), ART_BANK - PAL_BANK)
    tab('pal_lvl', [looks.index(t) * cl.DARKS for t in tints])
    return palette(tints[0], 0, own)


# ----------------------------------------------------------- levels and music
def music_and_levels():
    nlev = int(re.search(r'^NLEV = (\d+)', open(os.path.join(GEN, 'levels.asm')).read(), re.M).group(1))
    data, lv, songs = bytearray(), [], []
    for k in range(nlev):
        d = open(os.path.join(GEN, 'ddlev%s.prg' % chr(97 + k)), 'rb').read()[2:]
        lv.append((LEV_BANK, 0xa000 + len(data), len(d)))
        data += d
    put(LEV_BANK, data, 1)
    data = bytearray()
    for clock in (985248, 1022727):                         # the SID's pitches: PAL, NTSC
        f = [min(65535, round(440.0 * 2 ** ((n + 12 - 69) / 12) * 16777216 / clock)) for n in range(96)]
        songs.append(0xa000 + len(data))
        data += bytes(v & 255 for v in f) + bytes(v >> 8 for v in f)
    first = len(songs)
    for name in ('marche_funebre', 'opening_02', 'opening_03'):
        sg, secs = convert(os.path.join(ROOT, 'music', name + '.mid'))
        sg = bytearray(sg)
        if name != 'opening_03' and sg[-2] >= 0x80:         # play once: no rest before the loop
            del sg[-2]
        songs.append(0xa000 + len(data))
        data += sg
        print('%s: %d bytes, %.0f s' % (name, len(sg), secs))
    put(MUS_BANK, data, 1)
    for label, f in (('lvf_bank', lambda v: v[0]), ('lvf_hi', lambda v: v[1] >> 8), ('lvf_lo', lambda v: v[1] & 255),
                     ('lvf_nlo', lambda v: v[2] & 255), ('lvf_nhi', lambda v: v[2] >> 8)):
        tab(label, [f(v) for v in lv])
    asm.append('MF_PAL = $%04x\nMF_NTSC = $%04x\n' % tuple(songs[:first]))
    tab('mf_lo', [v & 255 for v in songs[first:]])
    tab('mf_hi', [v >> 8 for v in songs[first:]])


def glide():
    floors, t, data, start, rows, places = glides
    for k, f in enumerate(floors):
        put(GFLOOR_BANK + k, f, 1)
    put(GTAB_BANK, t + data, 1)
    tab('gv_lo', [0x3000 + v & 255 for v in start])
    tab('gv_hi', [0x3000 + v >> 8 for v in start])
    tab('gv_h', rows)
    # the hidden view and auto-map to the bitplanes (copy_view in src\\c65.asm): DMA jobs for F018A or B
    jobs = bytearray()
    for at, size, col in ((0, 192, 0), (192 * 16 * 6, 128, 192)):
        for r in range(16):
            for p in range(6):
                src = BACK_BANK * BLK + at + p * size * 16 + r * size
                dst = (p & 1) << 16 | 0xa000 + (p >> 1) * 0x2000 + r * 320 + col
                jobs += (bytes([0]) + size.to_bytes(2, 'little') + src.to_bytes(3, 'little')
                         + dst.to_bytes(3, 'little')).ljust(16, b'\0')
    put(COPY_BANK, jobs, 1)
    put(GPOS_BANK, b'', 1)
    blocks[GPOS_BANK], used[GPOS_BANK] = bytes(BLK), 0
    where = [None] * len(places)
    for k in sorted(range(len(places)), key=lambda k: -len(places[k][0])):
        out, at, _ = places[k]
        b, a = tuck(out)
        base = 0x2000 + a
        out = bytearray(out)
        for r in range(96):                                 # (its rays' addresses)
            v = out[r] + out[96 + r] * 256 + base
            out[r], out[96 + r] = v & 255, v >> 8
        blocks[b] = blocks[b][:a] + bytes(out) + blocks[b][a + len(out):]
        where[k] = (b, base, base + at['sq'], base + at['fl'], base + at['mo'])
    tab('gp_bank', [w[0] for w in where])
    for i, n in enumerate(('ray', 'sq', 'fl', 'mo')):
        tab('gp_%s_lo' % n, [w[i + 1] & 255 for w in where])
        tab('gp_%s_hi' % n, [w[i + 1] >> 8 for w in where])
    print('glide: %d floors, tables %d bytes, places in blocks %s' % (len(floors), len(t + data), ' '.join(str(w[0]) for w in where)))


def main():
    view()
    own = art()
    pal = palettes(own)
    music_and_levels()
    glide()
    tab('pal_first', pal[:192])
    asm.insert(1, ''.join('%s = %d\n' % (n, globals()[n]) for n in (
        'VT_BANK', 'TAB_BANK', 'RAY_BANK', 'MUS_BANK', 'FACE_BANK', 'STRIP_BANK', 'ALTP_BANK', 'TEX_BANK', 'MIP_BANK', 'BGC_BANK', 'BGP_BANK', 'ALT_BANK',
        'PAL_BANK', 'ART_BANK', 'BACK_BANK', 'GTAB_BANK', 'GFLOOR_BANK', 'COPY_BANK')))
    asm.insert(2, 'GFAR = %d\n' % len(glide65.FAR))
    # constants for the top of the program, tables for further down
    text = ''.join(asm).split('\n')
    const = [t for t in text if t[:1] == ';' or ' = ' in t]
    open(os.path.join(GEN, 'view.asm'), 'w').write('\n'.join(const) + '\n')
    open(os.path.join(GEN, 'view_tab.asm'), 'w').write('\n'.join(t for t in text if t not in const) + '\n')
    with open(os.path.join(GEN, 'banks.bin'), 'wb') as fh:
        for b in sorted(blocks):
            fh.write(blocks[b])
    open(os.path.join(GEN, 'banks.txt'), 'w').write(' '.join(map(str, sorted(blocks))))


if __name__ == '__main__':
    main()
