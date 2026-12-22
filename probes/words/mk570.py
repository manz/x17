"""Five-hundred-and-seventieth round: the conditions in AAC 0x93E .. 0x9A4.

Kit 568: 0x93E, 0x97F, 0x982, 0x98A and 0x9A4 clear p1, p2, p1, p5, p9 in both frames; 0x95B sets p2,
0x991 p1; 0x98C and 0x991 negate s4 under some p.  mk126's stream-on, then kit 463's frame and dump:
  p<qqq>_<k> / q<qqq>_<k>: only p<k> set / every p but p<k>.
  a_: 0x98A, 0x982, 0x97F, 0x9A4 in a row (p5, p1, p2, p9); b_: 0x93E, 0x95B (p1, p2); c_: 0x991 (p1).
  <a|b|c>_<p>_<g><k> / _z<g>: register k of s, e, R, A zero, or the group; p all <p> before.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk570.py [OUTDIR]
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
from mk568 import WORDS  # noqa: E402

W, NOP2, ALL = dict(WORDS), [K.NOP] * 2, range(1, 16)
SETS = {"a": ("98a", "982", "97f", "9a4"), "b": ("93e", "95b"), "c": ("991",)}


def one(w, p=0):
    return ENABLE + mk463.kit(w, False, p)


def pset(ks):
    return K.asm(*["x18.pset p%d" % k for k in ks]) + NOP2


def rows():
    out = []
    for q in ("93e", "97f", "982", "98a", "98c", "991"):
        out += [("p%s_%d" % (q, k), one(pset([k]) + W[q])) for k in ALL]
        out += [("q%s_%d" % (q, k), one(pset([j for j in ALL if j != k]) + W[q])) for k in ALL]
    for t, qs in SETS.items():
        w = [x for q in qs for x in W[q] + NOP2]
        out += [("%s_%d_z%s" % (t, p, g), one(zero(g) + w, p)) for g in ("s", "e", "R", "A", "seRA") for p in (0, 1)]
        out += [("%s_0_%s%d" % (t, g, k), one(K.asm(ZERO[g] % k) + NOP2 + w)) for g in "seRA" for k in ALL]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b"\xa5" * 256)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out570"))
