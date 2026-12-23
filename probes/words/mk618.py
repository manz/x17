"""Six-hundred-and-eighteenth round: the ms_used loop, a run of words, one flag a band.

  l<n>_<i>    the loop in the route's frame, n bands (e2), the stream STREAMS[i], registers.
  x<n>_<i>    the same, then the X cells from 0x13C0, each planted with 0x4000 | its address.
  o_<b>       28000012 a8551535 alone, the stream all bytes b, registers; ox_<b> the X cells.
  j<v>_<p>    00018410 00020000 alone with e2 = v and p4 = p, the others the other way, then a sled of ldi.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk618.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk459  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

COUNT, JUMP, FLAG, NOP = [0x00000010, 0xA0064840], [0x00018410, 0x00020000], [0x28000012, 0xA8551535], [0x40000005]
LOOP = COUNT + JUMP + FLAG + NOP
CELLS = range(0x13C0, 0x13DC)
STREAMS = [bytes([0xFE, 0x02, 0xE7, 0x66]) * 64, bytes([0xA6, 0x5C, 0x93, 0x35]) * 64]
E = [0x13C5, 0xE, 0, 0, 0xE, 0x12A5, 0, 0, 0xE, 0, 0xFFFD, 0xFFFF, 0, 0xD, 0]
R = [8, 0xE, 1, 0xE, 0xC00, 0, 0xC, 0x1451, 0x38, 0, 0, 4, 2, 0, 0x26]
A = [0x1498, 0x144E, 0x118D, 1, 0xCFF, 0xA7F, 0xF01, 8, 0x1461, 0x13C7, 0, 0xE, 1, 0x1460, 1]
S = [0, 0, 0, 4, 1, 0, 0, 1, 0, 0, 2, 0, 0, 0, 0]


def frame(e2):
    w = mk459.plant([(x, 0x4000 | x) for x in CELLS])
    w += K.asm(*("lde e%d, #%#x" % (i, e2 if i == 2 else v) for i, v in enumerate(E, 1)))
    w += K.asm(*("rimm R%d, #%#x" % (i, v) for i, v in enumerate(R, 1)))
    w += K.asm(*("lda A%d, #%#x" % (i, v) for i, v in enumerate(A, 1)))
    w += K.asm(*("ldi s%d, #%#x" % (i, v) for i, v in enumerate(S, 1)))
    return ENABLE + DELAY + w + K.asm(*K.p_all(0)) + [K.NOP]


def cells():
    body = []
    for i, a in enumerate(CELLS):
        body += K.asm("lda A13, #%#x" % a) + [K.NOP] + K.asm("dld s9, A13, s0, e0") + [K.NOP] + K.out_s(9, i)
    return body + C.marker(len(CELLS))


def close(words, x=False):
    return words + [K.NOP] * 3 + (cells() if x else C.dump_a()[0]) + K.asm("x17.halt") * 0x200


def jump(e2, p):
    w = ENABLE + DELAY + C.seeds(False) + K.asm("lde e2, #%#x" % e2) + K.asm(*K.p_all(1 - p)) + K.asm(*K.p_all(p, [i for i in range(1, 16) if i != 4]))
    return w + [K.NOP] + JUMP + close(K.asm(*["ldi s%d, #%#x" % (i, 0x700 + i) for i in range(1, 13)]))


def rows():
    for n in (1, 2, 3, 14):
        for i, s in enumerate(STREAMS):
            yield "l%d_%d" % (n, i), frame(n) + close(LOOP), s
            yield "x%d_%d" % (n, i), frame(n) + close(LOOP, True), s
    for b in (0, 0x55, 0xAA, 0xFF):
        yield "o_%02x" % b, frame(5) + close(FLAG), bytes([b]) * 256
        yield "ox_%02x" % b, frame(5) + close(FLAG, True), bytes([b]) * 256
    for v in (0, 1, 0x8000):
        for p in (0, 1):
            yield "j%x_%d" % (v, p), jump(v, p), PAT


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, data) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(data)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out618"))
