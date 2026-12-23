"""Five-hundred-and-eighty-second round: the group loop's bounds in 408002aa and 00000016 54640000 ...

Kit 579: 00000016 54640000 .. clears p1 when A10 (the group count, 2 in packet 3) is above some R.  0x6BB jumps in
every kit and silent packet, but silicon goes through it in packet 3: R2 against A10, it seems.
  r<k>: 00000016 54640000 .., every R zero but R<k> = A10 = 0x2A0 (15 rows): p1 1 names the R.
  a<R5>_<A10>: 00000016 54640000 .. with those two, every other R zero.
  t<R2>_<A10>: kit 88's 0x6BB with those two: s9 0xB if it jumped, 0xF if not.
  w<qqqq>_<f><p>: the words of 00000002 00000310 .. to 40a000e7 alone, frame f, p all p, kit 463's dump.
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
from mk579 import W0000001654640000  # noqa: E402

WORDS = [
    ("0000000200000310", [0x00000002, 0x00000310, 0x00040000, 0x10080000, 0x00000808, 0xC1040800]),
    ("408002aa01", [0x408002AA]),
    ("40002aa9", [0x40002AA9]),
    ("2ba0001224080000", [0x2BA00012, 0x24080000]),
    ("60400050aa060001", [0x60400050, 0xAA060001]),
    ("40281aa7", [0x40281AA7]),
    ("00000010a0076560", [0x00000010, 0xA0076560]),
    ("41200167", [0x41200167]),
    ("502e81a7", [0x502E81A7]),
    ("000000190002a038", [0x00000019, 0x0002A038, 0x21000048, 0xC0000280]),
    ("412400e7", [0x412400E7]),
    ("402c8fe7", [0x402C8FE7]),
    ("8011aeeb", [0x8011AEEB]),
    ("00000017a600c1e0", [0x00000017, 0xA600C1E0, 0x4003860A]),
    ("50002189", [0x50002189]),
    ("402e58e7", [0x402E58E7]),
    ("00000010a0078b80", [0x00000010, 0xA0078B80]),
    ("000000178003012b", [0x00000017, 0x8003012B, 0x60003800]),
    ("40a000e7", [0x40A000E7]),
]


def pair(r, a10, k=5):
    return mk544.zero("R") + K.asm("rimm R%d, #%#x" % (k, r), "lda A10, #%#x" % a10) + [K.NOP] * 2


def rows():
    out = [("r%d" % k, mk463.kit(pair(0x2A0, 0x2A0, k) + W0000001654640000, False, 0)) for k in range(1, 16)]
    out += [("a%x_%x" % v, mk463.kit(pair(*v) + W0000001654640000, False, 0))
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
