"""Six-hundred-and-thirteenth round: the transform's headroom scan, a run of words.

Every second pass silicon scans the block before it scales; x17 has no rule for 8e82ad57 7802a021 ...
  <w>_<i>     8e82ad57 7802a021 .. and c682ad45 with s1, s5 = PAIRS[i]: is it s5 <- max(s5, |s1|)?
  t<n>_<i>    s5 = PEAKS[i], s1 .. s4 as seeded, the first n of the words after the scan.
  st<k>_<i>   2416e010 4e140000 alone, R7 and e3 as seeded, s1, s5 = PAIRS[i], p2 = k.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk613.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

SCAN = [("8e82ad577802a021", [0x8E82AD57, 0x7802A021, 0xC2054540]), ("c682ad45", [0xC682AD45])]
TAIL = [[0x1CA0004E, 0x50056100], [0x46808325], [0x450081C5], [0x460081C5], [0x14B20970, 0x84004000]]
STORE = [0x2416E010, 0x4E140000]
PAIRS = [(0x100, 0x200), (0x200, 0x100), (0xFFFF00, 0x80), (0xFFFF00, 0x200), (0x100, 0xFFFF00),
         (0x800000, 0x100), (0x7FFFFF, 0x7FFFFE), (0, 0), (0x123456, 0x654321), (0xABCDEF, 0x0F0F0F)]
PEAKS = [0, 1, 0x1234, 0x7FFF, 0x31BFF, 0x100000, 0x200000, 0x3FFFFF, 0x400000, 0x7FFFFF]


def frame(words, s, p=0):
    head = C.seeds(False)
    for k, v in s:
        head += K.asm(*K.load24(k, v))
    body, _ = C.dump_a()
    return ENABLE + DELAY + head + K.asm(*K.p_all(p)) + [K.NOP] + words + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def rows():
    out = [("%s_%d" % (n, i), frame(w, ((1, a), (5, b)))) for n, w in SCAN for i, (a, b) in enumerate(PAIRS)]
    for n in range(1, len(TAIL) + 1):
        words = [x for w in TAIL[:n] for x in w + [K.NOP]]
        out += [("t%d_%d" % (n, i), frame(words, ((5, v),))) for i, v in enumerate(PEAKS)]
    return out + [("st%d_%d" % (p, i), frame(STORE, ((1, a), (5, b)), p)) for p in (0, 1) for i, (a, b) in enumerate(PAIRS[:4])]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out613"))
