"""Five-hundred-and-ninety-ninth round: how AAC finds a block's peak and its headroom.

  r<k>: 000101c2 00000000 .. alone, s<k> = 0x5A828; g<k>_<n>: s<k> = V[n], kit 463's frame A: which register it reads, and its result
    along a ladder of values.
  l<n>: 3282ad57 9802a076 .. with 4f8181d0 000381ff's head beside it, n times over X = XS, e4 0 so that nothing jumps: the peak.
  t<n>: l12 and then the first n words of 5d1d016d, 4300028a, 60a739d7 0d000500 .., 000101c2 00000000 ...
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk599.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

DC = [0x3282AD57, 0x9802A076, 0xC6044D01]
DF = [0x4F8181D0, 0x000381FF]
E3 = [0x5D1D016D]
E5 = [0x4300028A]
E6 = [0x60A739D7, 0x0D000500, 0x000E0010]
E9 = [0x000101C2, 0x00000000, 0x0000E000, 0x00080000, 0x00000808, 0xC0000024]
NOP2 = [K.NOP] * 2
V = (0, 1, 0x100, 0x16A0A, 0x5A828, 0x200000, 0x400000, 0x7FFFFF, 0xFFFFFF, 0xFA57D8, 0x800000)
XS = (0x16A0A, 0xFE95F6, 0xFC6FB3, 0x21E75, 0x3A36D, 0x100, 0xFA57D8, 0x5A828, 0x200000, 0x800001, 0x3)


def s(k, v):
    return K.asm(*K.load24(k, v)) + NOP2


def kit(w):
    return ENABLE + DELAY + mk463.kit(w, False, 0)


def rows():
    out = [("r%d" % k, kit(s(k, V[4]) + E9)) for k in range(1, 13)]
    out += [("g%d_%d" % (k, n), kit(s(k, v) + E9)) for k in (3, 5) for n, v in enumerate(V)]
    st = mk459.plant([(0x700 + i, v) for i, v in enumerate(XS)]) + K.asm("lda A12, #0x700", "lde e4, #0")
    st += s(5, 0) + s(3, 0)
    out += [("l%02d" % n, kit(st + (DC + DF) * n)) for n in range(1, 13)]
    tail = [E3, E5, E6, E9]
    return out + [("t%d" % n, kit(st + (DC + DF) * 12 + [x for w in tail[:n] for x in w])) for n in range(1, 5)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as st:
                st.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out599"))
