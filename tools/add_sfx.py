#!/usr/bin/env python3
"""Append sound effects captured by tools/re_sound.py to sidearms_snes/res/sfx.it.

usage: add_sfx.py WAVDIR [CMD:SECONDS ...]     (default: 0d:1.0 0e:1.0)

Each cmd_XX.wav is a MAME capture whose command starts at t0_abs (log header).
The effect is cut at SECONDS with a short fade, low-pass filtered and resampled
to 4 kHz (played with spcEffect pitch 1, like sfx0C), peak-normalised and
stored as signed 8-bit PCM (as the existing effects) in a copy of the existing sample/instrument
headers. Existing samples keep their indices (effects 0-7); new ones follow in
argument order (sfx0D = sample 8, sfx0E = sample 9).

Development only: needs MAME captures, so the resulting sfx.it is committed.
"""
from pathlib import Path
import re, struct, sys, wave
import numpy as np
from scipy.signal import resample_poly

ROOT = Path(__file__).resolve().parents[1]
IT = ROOT / 'sidearms_snes/res/sfx.it'
RATE = 4000
FADE = 0.06


def capture(wavdir, cmd, secs):
    log = (wavdir / f'cmd_{cmd}.log').read_text().splitlines()[0]
    t0 = float(re.search(r't0_abs=([0-9.]+)', log)[1])
    w = wave.open(str(wavdir / f'cmd_{cmd}.wav'))
    sr = w.getframerate()
    x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).reshape(-1, w.getnchannels())[:, 0].astype(float)
    x = x[int(t0 * sr):]
    on = np.nonzero(np.abs(x) > 0)[0]
    x = x[on[0]:on[0] + int(secs * sr)]
    y = resample_poly(x, RATE, sr)
    n = int(FADE * RATE)
    y[-n:] *= np.linspace(1, 0, n)
    y = y / np.abs(y).max() * 127
    # The existing effects are signed 8-bit (silence = 0) although the header's
    # Cvt flag is 0; smconv reads them as signed, so keep that convention.
    return np.round(y).clip(-128, 127).astype(np.int8).tobytes()


def main():
    wavdir = Path(sys.argv[1])
    specs = [a.split(':') for a in (sys.argv[2:] or ['0d:1.0', '0e:1.0'])]
    d = bytes(IT.read_bytes())
    orders, ins, samples, patterns = struct.unpack_from('<4H', d, 32)
    table = 192 + orders
    offs = list(struct.unpack_from(f'<{ins + samples + patterns}I', d, table))
    names = [d[o + 4:o + 16].split(b'\0')[0].decode() for o in offs[ins:ins + samples]]
    new = [(f'sfx{c.upper()}', capture(wavdir, c.lower(), float(s))) for c, s in specs]
    assert not set(n for n, _ in new) & set(names), 'effect already present'
    add = len(new)
    # Blocks keep their order; every pointer moves by the 8 bytes per added table pair.
    shift = 8 * add
    out = bytearray(d[:table])
    struct.pack_into('<2H', out, 34, ins + add, samples + add)
    end_hdr = table + 4 * (ins + samples + patterns)
    body = bytearray(d[end_hdr:])
    base = end_hdr + shift
    ins_offs = [o + shift for o in offs[:ins]]
    smp_offs = [o + shift for o in offs[ins:ins + samples]]
    pat_offs = [o + shift for o in offs[ins + samples:]]
    for k in range(samples):
        p = smp_offs[k] - base
        data = struct.unpack_from('<I', body, p + 72)[0]
        struct.pack_into('<I', body, p + 72, data + shift)
    tmpl_ins = d[offs[ins - 1]:offs[ins - 1] + 554]
    tmpl_smp = d[offs[ins + samples - 1]:offs[ins + samples - 1] + 80]
    for j, (name, pcm) in enumerate(new):
        smp_no = samples + j + 1
        inst = bytearray(tmpl_ins)
        inst[4:16] = name.encode().ljust(12, b'\0')
        inst[32:58] = name.encode().ljust(26, b'\0')
        for k in range(120):                      # keyboard table: note -> this sample
            inst[64 + 2 * k + 1] = smp_no
        ins_offs.append(base + len(body)); body += inst
        smp = bytearray(tmpl_smp)
        smp[4:16] = name.encode().ljust(12, b'\0')
        smp[20:46] = name.encode().ljust(26, b'\0')
        struct.pack_into('<I', smp, 48, len(pcm))
        struct.pack_into('<I', smp, 60, RATE)
        smp_offs.append(base + len(body))
        struct.pack_into('<I', smp, 72, base + len(body) + 80)
        body += smp + pcm
    out += struct.pack(f'<{len(ins_offs) + len(smp_offs) + len(pat_offs)}I', *ins_offs, *smp_offs, *pat_offs)
    out += body
    IT.write_bytes(out)
    print({'samples': names + [n for n, _ in new], 'added_bytes': [len(p) for _, p in new]})


if __name__ == '__main__':
    main()
