"""Field placement for the fully painted zero-head x00 (fact 1236): which bits pick the e and A
slots' sources and modes, the AGU y source, and the s5/s11 formulas.  Normal flow, one bundle a
file, the sweep's dump (../sweep/mk.py layout, 304 bytes).

  c_wN_bK   full paint with bit K of syllable N cleared (K a set bit of 0xB5 in each byte)
  s_wN_bK   full paint with bit K of syllable N set (K a clear bit of 0xB5)
  v<J>_<NAME>  seed set J (0..3) under NAME: full, or a part that wrote in the slot files
            (s4, s3, s1s4, s2s3, s3s5, s1s4s5s6).  Set 0 is kitlib's seeds; 1..3 use other
            values so each fitted formula meets distinct operands.

    python3 -I fields.py [OUTDIR]
"""
import functools
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402


def _load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


SW = _load("sweep_mk", os.path.join(HERE, "..", "sweep", "mk.py"))
SH = _load("shadow_mk", os.path.join(HERE, "mk.py"))

FULL = SH.painted(range(1, 7))
PARTS = (("full", range(1, 7)), ("s4", [4]), ("s3", [3]), ("s1s4", [1, 4]), ("s2s3", [2, 3]),
         ("s3s5", [3, 5]), ("s1s4s5s6", [1, 4, 5, 6]))


def _lcg(seed):
    x = seed
    while True:
        x = (x * 1103515245 + 12345) & 0x7FFFFFFF
        yield x >> 8


@functools.cache
def seed_set(j):
    """Seed lines: set 0 is kitlib's; 1 scales every register; 2 and 3 are pseudo-random 16-bit."""
    if j == 0:
        return tuple(K.seeds())
    rnd = _lcg(j)
    lines = []
    for k in range(1, 16):
        if j == 1:
            s, e, a, r = 0x351 * k - 0x2000, 0x2000 + 0x31 * k, 0x400 + 0x27 * k, 0x5000 + 0x103 * k
        else:
            s, e, a, r = (next(rnd) & 0xFFFF for _ in range(4))
            s = s - 0x10000 if s & 0x8000 else s
        lines += ["ldi s%d, #%d" % (k, s), "lde e%d, #%#x" % (k, e & 0xFFFF),
                  "lda A%d, #%#x" % (k, a & 0xFFFF), "rimm R%d, #%#x" % (k, r & 0xFFFF)]
    return tuple(K.asm(*lines))


@functools.cache
def dump():
    return tuple(SW.dump())


def probe(bundle, j, index):
    return (SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(seed_set(j)) + [K.NOP, K.NOP]
            + list(bundle) + [K.NOP, K.NOP] + list(dump()))


def flips():
    for n in range(1, 7):
        for k in range(32):
            b = list(FULL)
            b[n] ^= 1 << k
            yield ("c" if FULL[n] >> k & 1 else "s") + "_w%d_b%02d" % (n, k), b


def file_list():
    out = [("v%d_%s" % (j, name), SH.painted(syls), j) for j in range(4) for name, syls in PARTS]
    out += [(name, b, 0) for name, b in flips()]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, b, j) in enumerate(file_list(), 1):
            K.write(out, name, probe(b, j, i))
            f.write("%d %s %d %s\n" % (i, name, j, " ".join("%08x" % x for x in b)))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out_fields"))
