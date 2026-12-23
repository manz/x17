"""Five-hundred-and-sixty-fourth round: does 0a0001d0 80a20017 jump over the group loop at 1c000016 14050400 ..?

ck138: at 1c229617 11048a93 .. silicon's R13 is the group count, so it ran 1c000016 14050400 ..'s loop; x17 jumps 0x5F2 -> 0x64E
whatever p holds (948).  mk126's stream-on, then kit 463's frame and dump:
  r<n>_<c>: the route's registers at 00200017 50010003 .. with Y:0x13C5 = c, the first n words of 00200017 50010003 .. to 00600010 6044d030
  (n < 5: the jump word is not in; n = 5 or 6: cut if it jumped).
  j_<k>: 0a0001d0 80a20017 alone, only p<k> set (0: none).
  jn_<k>: 0a0001d0 80a20017 alone, every p but p<k>.
  jz<g>: 0a0001d0 80a20017 alone, group g of s, e, R, A zero.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk564.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk191 import half  # noqa: E402
from mk544 import zero  # noqa: E402
from mk550 import lda  # noqa: E402

S, E, R, A = ({3: 1, 4: 4, 5: 0x7E, 7: 1, 8: 1, 11: 2},
              {2: 0x129E, 3: 0x31, 4: 1, 5: 0x480, 6: 1, 10: 0x285A, 11: 0x30, 12: 0x3A0, 14: 0xFFFF},
              {2: 1, 3: 0x31, 4: 0x31, 5: 0xC00, 6: 0x31, 7: 0x3A0, 8: 0x1451, 9: 0x30, 12: 1, 13: 0x110},
              {1: 0x7E, 3: 0x31, 4: 1, 5: 0xCFF, 6: 0xA7F, 7: 0x31, 8: 1, 9: 1, 10: 0x31, 12: 0x480, 15: 1})
P = (1, 3, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15)
JUMP = [0x0A0001D0, 0x80A20017]
WORDS = [[0x00200017, 0x50010003, 0xA0000044], [0xABA00017, 0x0310A812, 0x26000104], [0x8050AEAC], [0x082A09CB], JUMP, [0x808C0C2C]]


def pset(ks):
    return K.asm(*["x18.pset p%d" % k for k in ks]) + [K.NOP] * 2


def route(count):
    out = [w for a, v in ((0x129E, 5), (0x13C5, count)) for w in half(a, v)]
    for k in range(1, 16):
        out += K.asm(*K.load24(k, S.get(k, 0)), "lde e%d, #%#x" % (k, E.get(k, 0)), "rimm R%d, #%#x" % (k, R.get(k, 0)))
        if k != 13:
            out += lda(k, A.get(k, 0))
    return out + pset(P)


def rows():
    def one(w):
        return ENABLE + mk463.kit(w, False, 0)

    out = [("r%d_%d" % (n, c), one(route(c) + [w for x in WORDS[:n] for w in x])) for c in (2, 0) for n in range(7)]
    out += [("j_%d" % k, one(pset([k] if k else []) + JUMP)) for k in range(16)]
    out += [("jn_%d" % k, one(pset([j for j in range(1, 16) if j != k]) + JUMP)) for k in range(16)]
    return out + [("jz%s" % g, one(zero(g) + JUMP)) for g in ("s", "e", "R", "A", "seRA")]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xa5" * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out564"))
