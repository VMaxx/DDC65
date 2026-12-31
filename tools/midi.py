"""Minimal standard-MIDI-file reader (format 0/1), stdlib only."""
import struct


def _varlen(d, i):
    v = 0
    while True:
        b = d[i]; i += 1
        v = (v << 7) | (b & 0x7F)
        if not b & 0x80:
            return v, i


def read_midi(path):
    """Return (ppq, tempo_map, notes).

    notes: list of (start_tick, end_tick, channel, pitch, velocity, track)
    tempo_map: sorted list of (tick, usec_per_quarter)
    """
    d = open(path, 'rb').read()
    if d[:4] != b'MThd':
        raise ValueError('not a MIDI file')
    hlen, fmt, ntrk, div = struct.unpack('>IHHH', d[4:14])
    if div & 0x8000:
        raise ValueError('SMPTE timing not supported')
    pos = 8 + hlen
    tempos = []
    notes = []
    programs = {}
    for t in range(ntrk):
        while d[pos:pos + 4] != b'MTrk':
            pos += 8 + struct.unpack('>I', d[pos + 4:pos + 8])[0]
        ln = struct.unpack('>I', d[pos + 4:pos + 8])[0]
        i, end = pos + 8, pos + 8 + ln
        pos = end
        tick = 0
        status = 0
        on = {}
        while i < end:
            dt, i = _varlen(d, i)
            tick += dt
            b = d[i]
            if b == 0xFF:
                typ = d[i + 1]
                ln2, i = _varlen(d, i + 2)
                if typ == 0x51:
                    tempos.append((tick, int.from_bytes(d[i:i + 3], 'big')))
                i += ln2
                if typ == 0x2F:
                    break
                continue
            if b in (0xF0, 0xF7):
                ln2, i = _varlen(d, i + 1)
                i += ln2
                continue
            if b & 0x80:
                status = b; i += 1
            hi, ch = status & 0xF0, status & 0x0F
            if hi in (0xC0, 0xD0):
                if hi == 0xC0:
                    programs.setdefault(ch, d[i])
                i += 1
                continue
            a, v = d[i], d[i + 1]
            i += 2
            if hi == 0x90 and v > 0:
                on.setdefault((ch, a), []).append((tick, v))
            elif hi == 0x80 or (hi == 0x90 and v == 0):
                lst = on.get((ch, a))
                if lst:
                    s, vel = lst.pop(0)
                    if tick > s:
                        notes.append((s, tick, ch, a, vel, t))
        for (ch, a), lst in on.items():
            for s, vel in lst:
                notes.append((s, tick, ch, a, vel, t))
    tempos.sort()
    if not tempos or tempos[0][0] != 0:
        tempos.insert(0, (0, 500000))
    notes.sort()
    return div, tempos, notes, programs


def tick_to_seconds(ppq, tempos):
    """Return a function converting ticks to seconds."""
    segs = []
    sec = 0.0
    for k, (tk, us) in enumerate(tempos):
        segs.append((tk, sec, us))
        if k + 1 < len(tempos):
            sec += (tempos[k + 1][0] - tk) * us / 1e6 / ppq

    def conv(t):
        lo = 0
        for k, s in enumerate(segs):
            if s[0] <= t:
                lo = k
            else:
                break
        tk, sec0, us = segs[lo]
        return sec0 + (t - tk) * us / 1e6 / ppq
    return conv
