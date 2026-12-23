"""Five-hundred-and-fifty-ninth round: the short-window flag p3 over a run of words, closed.

Kit 558: 889e1001 00000500 .. writes p3 (1 for A8 = 2, 0 for 0), 00000018 002c0000 .. jumps on p3 as it stood and leaves it 1, 88001804 01800518 ..
jumps on p3 clear.  f0142030 44660010 cleared p1 .. p3 elsewhere (925, data dependent) but not over a nonzero Y word.
Kit 463's frame A and dump:
  w0_<V>_<p>: 889e1001 00000500 .., A8 = V.          w7_only3 / w7_not3: 00000018 002c0000 .., p3 only / all but p3.
  z2_<p>: f0142030 44660010, Y:[e1] = 0.          n2_1: the same, p all 1, Y:[e1] = 0x8001.
  w4_1: d0144210 4014010a, p all 1.               ff_<f>_<p>: 000001d6 90904000 600021ac, frame f.
  seq_<V>_<p>: 889e1001 00000500 .. to d0144210 4014010a in a row, A8 = V, R1 = 0, Y:0x13C2 and Y:0x2A6A .. 0x2A6C 0, then the dump.
Read 292 bytes.  Wipe first.

    python3 -I mk559.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk191 import half  # noqa: E402
from mk550 import lda  # noqa: E402
from mk558 import W0, W2, W7, ps  # noqa: E402

WFB, WFD = [0x30162A30, 0x44160000], [0xC0144210, 0x401402A6]
WFF, W4 = [0x000001D6, 0x90904000, 0x600021AC], [0xD0144210, 0x4014010A]


def cell(word, v, p):
    """word with Y:0x1010 (frame A's Y:[e1]) = v, s9 put back."""
    pre = K.asm(*K.load24(9, v)) + K.store(9, 0x1010) + K.asm("ldi s9, #0x923")
    return mk463.kit(pre + [K.NOP] * 2 + word, False, p)


def seq(v, p):
    plant = [w for a in (0x13C2, 0x2A6A, 0x2A6B, 0x2A6C) for w in half(a, 0)]
    return plant + mk463.kit(lda(8, v) + K.asm("rimm R1, #0") + [K.NOP] * 2 + W0 + W7 + WFB + WFD + WFF + W2 + W4, False, p)


def rows():
    out = [("seq_%x_%d" % (v, p), seq(v, p)) for v in (2, 0, 1, 3) for p in (0, 1)]
    out += [("w0_%x_%d" % (v, p), mk463.kit(lda(8, v) + [K.NOP] * 2 + W0, False, p)) for v in (1, 3, 4, 0x280, 0xFFFF, 2) for p in (0, 1)]
    out += [("w7_only3", ps(W7, (3,))), ("w7_not3", ps(W7, [j for j in range(1, 16) if j != 3]))]
    out += [("z2_%d" % p, cell(W2, 0, p)) for p in (1, 0)] + [("n2_1", cell(W2, 0x8001, 1)), ("w4_1", mk463.kit(W4, False, 1))]
    return out + [("ff_%s_%d" % (f, p), mk463.kit(WFF, f == "B", p)) for f in "AB" for p in (0, 1)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out559"))
