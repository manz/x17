"""Five-hundred-and-sixty-sixth round: the conditions in AAC's group loop (0x5F7, 0x605, 0x608, 0x60B).

Kit 565: 0x5F7 sets p1 in both frames and not on the route; 0x605 sets p2; 0x608 sets p1 on the route
and not in the frames; 0x60B is cut with every p set.  0x5FA is cut in both frames and runs on the
route.  mk126's stream-on, then kit 463's frame and dump, p all clear unless named:
  a_<g><k>: 0x5F7 (p1) and 0x605 (p2), register k of s, e, R, A zero; a_z<g>: the whole group zero.
  b_<g><k>, b_z<g>: 0x608 the same way.
  f_z<g>, f_<g><k>: 0x5FA the same way (which register cuts it).
  j_<k>: 0x60B, only p<k> set (0: none).  A cut row jumped.
  l_<k>: 0x60B, only p<k> set, halts up to q + 0x26F and the dump from there: full if it landed.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk566.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk544 import ZERO, zero  # noqa: E402
from mk565 import WORDS  # noqa: E402

W = dict(WORDS)
NOP2, HOP = [K.NOP] * 2, 0x26F


def one(w):
    return ENABLE + mk463.kit(w, False, 0)


def pset(k):
    return K.asm("x18.pset p%d" % k) + NOP2 if k else NOP2


def landing(k):
    w = one(pset(k) + W["60b"])
    at = [i for i in range(len(w)) if w[i:i + 3] == W["60b"]][0]
    return w[:at + 3] + NOP2 + K.asm("x17.halt") * (HOP - 5) + w[at + 3:]


def rows():
    out = []
    for tag, w in (("a", W["5f7"] + NOP2 + W["605"]), ("b", W["608"]), ("f", W["5fa"])):
        out += [("%s_z%s" % (tag, g), one(zero(g) + w)) for g in ("s", "e", "R", "A", "seRA")]
        out += [("%s_%s%d" % (tag, g, k), one(K.asm(ZERO[g] % k) + NOP2 + w)) for g in "seRA" for k in range(1, 16)]
    out += [("j_%d" % k, one(pset(k) + W["60b"])) for k in range(16)]
    return out + [("l_%d" % k, landing(k)) for k in (0, 1, 2)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xa5" * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out566"))
