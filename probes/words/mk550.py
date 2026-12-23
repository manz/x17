"""Five-hundred-and-fiftieth round: what 00000419 53304000 ..'s p2 tests.

00000419 53304000 81008701 81e78000 is an x16-getb x19 whose w3[23:20] = 0xE names
p<w2[17:14]> = p2 (647).  On the route p2 is 1 before it and 0 at 4862ac2b (ck133: a0200017 60300002 .. has 0a00004c's
R1), kit 547's frames leave p2 1 with p all 1.  mk126's stream-on, then kit 463's frame, the word
and its dump (.stream files: the byte repeated):
  s<XX>_<p>: stream byte XX (its top four bits are read first), frame A, p all 0 / 1.
  b<XX>_0: frame B.
  A<k>: stream 00, frame A, p all 0, A<k> 0 (k 1 .. 15); az: all of them 0.
  r<XX>: the route's s, A and p at 00000419 53304000 .. (ck133), stream XX.
Read 292 bytes.  Wipe first.

    python3 -I mk550.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402

WORD = [0x00000419, 0x53304000, 0x81008701, 0x81E78000]
STREAMS = (0x00, 0x10, 0x20, 0x40, 0x80, 0xF0)
ROUTE_S = {2: 0xFFFFFF, 4: 4, 8: 1, 11: 2}
ROUTE_A = {1: 0x1485, 3: 0x31, 4: 0x14A9, 5: 0xCFF, 6: 0xA7F, 7: 0xF01, 8: 0x1101, 9: 1, 10: 0x440, 12: 0xC7F, 15: 1}
ROUTE_P = (1, 2, 4, 5, 6, 10, 11, 12, 13, 14, 15)


def lda(k, v):
    return K.asm("lda A%d, #%#x" % (k, v))


def route():
    w = []
    for k in range(1, 16):
        w += K.asm(*K.load24(k, ROUTE_S.get(k, 0)))
        if k != 13:
            w += lda(k, ROUTE_A.get(k, 0))
    return w + K.asm(*["x18.pset p%d" % k for k in ROUTE_P])


def kit(pre, shift, p):
    return ENABLE + mk463.kit(pre + [K.NOP] * 2 + WORD, shift, p)


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("s%02x_%d" % (b, p), b, kit([], False, p)) for b in STREAMS for p in (0, 1)]
    rows += [("r%02x" % b, b, kit(route(), False, 0)) for b in STREAMS]
    rows += [("b%02x_0" % b, b, kit([], True, 0)) for b in STREAMS]
    rows += [("A%d" % k, 0, kit(lda(k, 0), False, 0)) for k in range(1, 16)]
    rows += [("az", 0, kit([w for k in range(1, 16) for w in lda(k, 0)], False, 0))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, b, words) in enumerate(rows, 1):
            K.write(out, name, words)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(bytes([b]) * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out550"))
