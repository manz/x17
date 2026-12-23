"""Six-hundred-and-third round: which word between 0xB6F and 0x5ED sets p9, and AAC's group flag.

ck151 and ck153: p9 is 0 at 0xB6F's first arrival and 1 at 0x5ED's second.
  w<qqqq>_<f><p>: the route's word, frame f, p all p.
  g<qqqq>_<n>: 0x1EEF / 0x1DC0 (p2) with A12 0x2C0 and R5 = R3 = BOUND[n]: >= or >, signed or not.
  j<qqqq>_<p>: 0x1F1C / 0x1DED with only p<p> set (p0: none): the flag that ends the group loop.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk603.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT  # noqa: E402
from mk574 import DELAY  # noqa: E402

WORDS = [
    ("0b6f", [0x5005DAC6]),
    ("0b70", [0x4180028A]),
    ("0b71", [0x42E40227]),
    ("0b72", [0x18C5DAF7, 0xC00E0000, 0x8360040A]),
    ("0b75", [0x00C5D899, 0x02142000, 0x25010016, 0x09C63001]),
    ("0b79", [0x1C000015, 0x26C383A0]),
    ("0b7b", [0x0D0999CB]),
    ("058a", [0x4405DAE6]),
    ("058b", [0x4180022A]),
    ("058c", [0x2C000019, 0x00060614, 0x0858A000, 0x21F20000]),
    ("0596", [0xB0A689D6, 0x00A04500, 0x60002180]),
    ("0599", [0x8050302B]),
    ("05b8", [0x80362A8B]),
    ("05b9", [0x9C000016, 0x00150000, 0xEC100000]),
    ("05bc", [0x80A5D836, 0x01008000, 0x80000100]),
    ("05bf", [0x00000000, 0x16640048, 0x00000000, 0x00000002, 0x30100020, 0x00000010, 0x00000000]),
    ("05c8", [0x2414C810, 0x4C14013C]),
    ("05ca", [0x3016C890, 0x4C160000]),
    ("05cc", [0xC014C890, 0x4C1602A6]),
    ("05ce", [0x00000802, 0x00000000, 0x06802000, 0x20580000, 0x0000F018, 0x01801000]),
    ("05d4", [0xD0156810, 0x4014010A]),
    ("05d7", [0x64156810, 0x4414012A]),
    ("05e0", [0x28F64690, 0x46860000]),
    ("05e2", [0x10004004, 0x00000582, 0x00100000, 0x20000000, 0x00000839, 0x32060000]),
    ("196e", [0x00000018, 0xC0000005, 0x3414D408, 0xA0538A00]),
    ("1972", [0x408002CA]),
    ("1973", [0x80248EAC]),
    ("05ea", [0x00200017, 0x50010003, 0xA0000044]),
]
FLAG = [
    ("1eef", [0x00200019, 0x00045000, 0x104E0000, 0x01D62803]),
    ("1dc0", [0x00200019, 0x00045000, 0x10560000, 0x01D61803]),
]
JUMP = [
    ("1f1c", [0x60830017, 0x40000000, 0x41F14406]),
    ("1ded", [0x40820017, 0x40000000, 0x41F1440A]),
]
BOUND = (0x2BF, 0x2C0, 0x2C1, 0x8000)


def frame(words, shift, p):
    return ENABLE + DELAY + mk463.kit(words, shift, p)


def rows():
    out = [("w%s_%s%d" % (q, f, p), frame(w, f == "B", p)) for q, w in WORDS for f in "AB" for p in (0, 1)]
    for q, w in FLAG:
        for n, v in enumerate(BOUND):
            regs = K.asm("lda A12, #0x2c0") + K.asm("rimm R5, #%#x" % v) + K.asm("rimm R3, #%#x" % v)
            out.append(("g%s_%d" % (q, n), frame(regs + [K.NOP] + w, False, 0)))
    for q, w in JUMP:
        out += [("j%s_%d" % (q, k), frame((K.asm("x18.pset p%d" % k) if k else []) + [K.NOP] + w, False, 0))
                for k in range(16)]
    return out


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out603"))
