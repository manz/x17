"""Six-hundred-and-ninth round: the words from AAC 0x1913 to 0x1DED that x17 still refuses.

Packet 5 stops at 0x1A2E.  Each word alone, census.py's _a frame, gen.py (A) and shifted (B)
seeds, p all 0 (0) and all 1 (1), then 0x1A2E's test over s7 and s5.
  QQQQ_S_P  the word at AAC q 0xQQQQ, seeds S, p all P.
  t<i>_<P>  0x1A2E with s7, s5 = PAIRS[i], p all P.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk609.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

WORDS = [
    (0x1A2E, [0x60B5396D]),
    (0x1A2F, [0x4000000E, 0x08748700]),
    (0x19CE, [0x4000000E, 0x03748700]),
    (0x1A68, [0x1CE293CE, 0x00A40008]),
    (0x1A6C, [0x38000016, 0x60082000, 0x8BD2AA06]),
    (0x1ACB, [0x0C000017, 0x4002A002, 0xC0504800]),
    (0x1AF3, [0x00000019, 0xB1000220, 0x00002000, 0x21A10001]),
    (0x1B08, [0x00400016, 0x04043001, 0x40201000]),
    (0x1B19, [0x80000003, 0x1FF80280, 0xB0040400, 0x08100002, 0x00001808, 0x04B44040]),
    (0x1B26, [0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04881A00]),
    (0x1B36, [0xC0000003, 0x1FF80280, 0xB0460400, 0x08080003, 0x00001808, 0x04744040]),
    (0x1B67, [0x80400016, 0x02043000, 0x40201000]),
    (0x1B74, [0x00000003, 0x1FF80281, 0xB0080400, 0x08080004, 0x00001808, 0x04744040]),
    (0x1B83, [0x00000002, 0x00000280, 0x00460200, 0x08080003, 0x00061810, 0x04481A00]),
    (0x1913, [0x21510017, 0x171000C0, 0x40000110]),
    (0x194F, [0x00000019, 0x0002A370, 0x42000082, 0xD4000900]),
    (0x195D, [0x00800016, 0x00B70158, 0x81FFEF00]),
    (0x1D87, [0x8E82AD57, 0x7802A021, 0xC2054540]),
    (0x1DBA, [0xA0000004, 0x00000582, 0x00060000, 0x00180003, 0x00102820, 0x09404000]),
    (0x1DDD, [0xD8954899, 0x5F9C0001, 0x80CE0001, 0xC0038001]),
    (0x1DED, [0x40820017, 0x40000000, 0x41F1440A]),
    (0x1A77, [0x48029590, 0x20007A1E]),
]
PAIRS = [(0, 0), (1, 0), (0, 1), (5, 5), (4, 5), (6, 5), (0xFFFFFF, 0), (0x800000, 1), (0x10000, 0), (0x8000, 0)]


def frame(words, shift, p, s=()):
    head = C.seeds(shift)
    for k, v in s:
        head += K.asm(*K.load24(k, v))
    body, _ = C.dump_a()
    return ENABLE + DELAY + head + K.asm(*K.p_all(p)) + [K.NOP] + words + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def rows():
    out = [("%04x_%s_%d" % (q, s, p), frame(w, s == "B", p)) for q, w in WORDS for s in "AB" for p in (0, 1)]
    return out + [("t%d_%d" % (i, p), frame(WORDS[0][1], False, p, ((7, a), (5, b)))) for i, (a, b) in enumerate(PAIRS) for p in (0, 1)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out609"))
