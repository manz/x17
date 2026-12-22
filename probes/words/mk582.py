"""Five-hundred-and-eighty-second round: the group loop's bounds in AAC 0x6BB and 0x705.

Kit 579: 0x705 clears p1 when A10 (the group count, 2 in packet 3) is above some R.  0x6BB jumps in
every kit and silent packet, but silicon goes through it in packet 3: R2 against A10, it seems.
  r<k>: 0x705, every R zero but R<k> = A10 = 0x2A0 (15 rows): p1 1 names the R.
  a<R5>_<A10>: 0x705 with those two, every other R zero.
  t<R2>_<A10>: kit 88's 0x6BB with those two: s9 0xB if it jumped, 0xF if not.
  w<qqqq>_<f><p>: the words of 0x6B4 .. 0x6E5 alone, frame f, p all p, kit 463's dump.
Read 292 bytes.  Wipe first.

    python3 -I mk582.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk88  # noqa: E402
import mk463  # noqa: E402
import mk544  # noqa: E402
from mk579 import W705  # noqa: E402

WORDS = [
    ("6b4", [0x00000002, 0x00000310, 0x00040000, 0x10080000, 0x00000808, 0xC1040800]),
    ("6ba", [0x408002AA]),
    ("6c0", [0x40002AA9]),
    ("6c1", [0x2BA00012, 0x24080000]),
    ("6c6", [0x60400050, 0xAA060001]),
    ("6c8", [0x40281AA7]),
    ("6ca", [0x00000010, 0xA0076560]),
    ("6cc", [0x41200167]),
    ("6cd", [0x502E81A7]),
    ("6ce", [0x00000019, 0x0002A038, 0x21000048, 0xC0000280]),
    ("6d2", [0x412400E7]),
    ("6d3", [0x402C8FE7]),
    ("6d4", [0x8011AEEB]),
    ("6d6", [0x00000017, 0xA600C1E0, 0x4003860A]),
    ("6d9", [0x50002189]),
    ("6db", [0x402E58E7]),
    ("6dc", [0x00000010, 0xA0078B80]),
    ("6de", [0x00000017, 0x8003012B, 0x60003800]),
    ("6e5", [0x40A000E7]),
]


def pair(r, a10, k=5):
    return mk544.zero("R") + K.asm("rimm R%d, #%#x" % (k, r), "lda A10, #%#x" % a10) + [K.NOP] * 2


def rows():
    out = [("r%d" % k, mk463.kit(pair(0x2A0, 0x2A0, k) + W705, False, 0)) for k in range(1, 16)]
    out += [("a%x_%x" % v, mk463.kit(pair(*v) + W705, False, 0))
            for v in ((1, 2), (2, 2), (3, 2), (0x8000, 2), (2, 0x8000), (0, 0x8000))]
    out += [("t%x_%x" % v, mk88.kit(K.p_all(0) + ["rimm R2, #%#x" % v[0], "lda A10, #%#x" % v[1]]))
            for v in ((0, 0), (0, 2), (1, 2), (2, 2), (3, 2), (0x8000, 2), (2, 0x8000))]
    return out + [("w%s_%s%d" % (q, f, p), mk463.kit(w, f == "B", p)) for q, w in WORDS for f in "AB" for p in (0, 1)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out582"))
