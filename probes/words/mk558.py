"""Five-hundred-and-fifty-eighth round: how the program tells short windows at a run of words.

0x4ED reads 2 bits into A8 (and e9).  Where they are 2 (packet 3), silicon runs a run of words, which
88001804 01800518 10000000 08200000 00000000 03000000 jumps over; 940 found no condition
for that jump.  f0142030 44660010 f0142030 44660010 writes p3 just before and has 2 in S[5:3].  Kit 463's
frame A and dump:
  w2_A8_<V>: f0142030 44660010, p all 0, only A8 = V (0 .. 4, 0xFFFF); w2_p_<V>: p all 1, V 0, 2.
  w2_A<k>: f0142030 44660010, p all 0, only A<k> = 2 (k 1 .. 15 but 8, 13).
  w2_e9: e9 = 2.
  w6_0 / w6_1: 88001804 01800518 .., p all 0 / 1; w6_only<k> / w6_not<k>: only p<k> set / all but p<k>.
  w7_0 / w7_1: 00000018 002c0000 30006000 c0000100, p all 0 / 1.
  w0_<V>: 889e1001 00000500 .. 889e1001 .., A8 = V (0, 2).
A taken jump leaves the dump cut or empty.  Read 292 bytes.  Wipe first.

    python3 -I mk558.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk550 import lda  # noqa: E402

W0 = [0x889E1001, 0x00000500, 0xF000C000, 0x20000100, 0x00000000, 0xC0200900, 0x00000000]
W2 = [0xF0142030, 0x44660010]
W6 = [0x88001804, 0x01800518, 0x10000000, 0x08200000, 0x00000000, 0x03000000]
W7 = [0x00000018, 0x002C0000, 0x30006000, 0xC0000100]


def ps(word, ks):
    return mk463.kit(K.asm(*["x18.pset p%d" % k for k in ks]) + [K.NOP] * 2 + word, False, 0)


def rows():
    a = lambda w, k, v, p=0: mk463.kit(lda(k, v) + [K.NOP] * 2 + w, False, p)  # noqa: E731
    out = [("w2_A8_%x" % v, a(W2, 8, v)) for v in (2, 0, 1, 3, 4, 0xFFFF)] + [("w2_p_%d" % v, a(W2, 8, v, 1)) for v in (0, 2)]
    out += [("w6_%d" % p, mk463.kit(W6, False, p)) for p in (0, 1)]
    for k in (3, 1, 2, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15):
        out += [("w6_only%d" % k, ps(W6, (k,))), ("w6_not%d" % k, ps(W6, [j for j in range(1, 16) if j != k]))]
    out += [("w7_%d" % p, mk463.kit(W7, False, p)) for p in (0, 1)] + [("w0_%d" % v, a(W0, 8, v)) for v in (0, 2)]
    out += [("w2_e9", mk463.kit(K.asm("lde e9, #2") + [K.NOP] * 2 + W2, False, 0))]
    return out + [("w2_A%d" % k, a(W2, k, 2)) for k in range(1, 16) if k not in (8, 13)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out558"))
