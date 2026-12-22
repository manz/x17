"""Five-hundred-and-eighty-third round: what kits 580 to 582 leave open.

Frame A, kit 463's dump, p clear unless said:
  j<qqqq>_<b>: p<k> = bit b of k: the four rows spell the p a jump tests.
  z<qqqq>_<g>: group g zero: what the word's p write compares (g: s, e, R, A, all).
  a<qqqq>_<b>: A<k> = 0x2A0 where bit b of k is set, else 0: the A that 0x878, 0x8C0, 0x8CF test for p11.
  m<qqqq>_<v>: every A = v.
  f_<g>: 0x7AB with only group g set, register k = 1 << (k - 1): its sum names its terms.
  y_<f><p>: 0x772, then e<k> <- Y:[e<k>] for every k: where it stores.
Read 292 bytes.  Wipe first.

    python3 -I mk583.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk544  # noqa: E402
import mk578  # noqa: E402
import mk580  # noqa: E402
import mk582  # noqa: E402
from mk581 import bits  # noqa: E402

W = dict(mk578.WORDS + mk580.WORDS + mk582.WORDS)
JUMPS = ("6d6", "6de", "741", "752", "75c", "76b", "7a3", "7b2", "7b7")
CONDS = ("738", "741", "759", "769", "77b", "7a3", "7ad")
NOP2 = [K.NOP] * 2
READ_Y = [0x40002009 | k << 5 | k << 9 for k in range(1, 16)]


def every_a(values):
    return K.asm(*["lda A%d, #%#x" % kv for kv in values]) + NOP2


def frame(q, pre=()):
    return mk463.kit(list(pre) + W[q], False, 0)


def rows():
    out = [("j%s_%d" % (q, b), frame(q, bits(b))) for q in JUMPS for b in range(4)]
    out += [("z%s_%s" % (q, n), frame(q, mk544.zero(g))) for q in CONDS
            for n, g in (("s", "s"), ("e", "e"), ("R", "R"), ("A", "A"), ("all", "seRA"))]
    for q in ("878", "8c0", "8cf"):
        out += [("a%s_%d" % (q, b), frame(q, every_a([(k, 0x2A0 * (k >> b & 1)) for k in range(1, 16)]))) for b in range(4)]
        out += [("m%s_%x" % (q, v), frame(q, every_a([(k, v) for k in range(1, 16)]))) for v in (1, 2, 0x8000)]
    line = {"A": "lda A%d, #%#x", "R": "rimm R%d, #%#x", "e": "lde e%d, #%#x"}
    out += [("f_%s" % g, frame("7ab", mk544.zero("seRA") + K.asm(*[line[g] % (k, 1 << (k - 1)) for k in range(1, 16)]) + NOP2))
            for g in "ARe"]
    return out + [("y_%s%d" % (f, p), mk463.kit(W["772"] + NOP2 + READ_Y, f == "B", p)) for f in "AB" for p in (0, 1)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out583"))
