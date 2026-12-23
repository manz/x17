"""Six-hundred-and-third round: which word between 5005dac6 and aba00017 0310a812 .. sets p9, and the group flag.

ck151 and ck153: p9 is 0 at 5005dac6's first arrival and 1 at aba00017 0310a812 ..'s second.
  w<qqqq>_<f><p>: the route's word, frame f, p all p.
  g<qqqq>_<n>: 00200019 00045000 .. / 00200019 00045000 .. (p2) with A12 0x2C0 and R5 = R3 = BOUND[n]: >= or >, signed or not.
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
    ("5005dac6", [0x5005DAC6]),
    ("4180028a", [0x4180028A]),
    ("42e40227", [0x42E40227]),
    ("18c5daf7c00e0000", [0x18C5DAF7, 0xC00E0000, 0x8360040A]),
    ("00c5d89902142000", [0x00C5D899, 0x02142000, 0x25010016, 0x09C63001]),
    ("1c00001526c383a0", [0x1C000015, 0x26C383A0]),
    ("0d0999cb", [0x0D0999CB]),
    ("4405dae6", [0x4405DAE6]),
    ("4180022a", [0x4180022A]),
    ("2c00001900060614", [0x2C000019, 0x00060614, 0x0858A000, 0x21F20000]),
    ("b0a689d600a04500", [0xB0A689D6, 0x00A04500, 0x60002180]),
    ("8050302b", [0x8050302B]),
    ("80362a8b", [0x80362A8B]),
    ("9c00001600150000", [0x9C000016, 0x00150000, 0xEC100000]),
    ("80a5d83601008000", [0x80A5D836, 0x01008000, 0x80000100]),
    ("0000000016640048", [0x00000000, 0x16640048, 0x00000000, 0x00000002, 0x30100020, 0x00000010, 0x00000000]),
    ("2414c8104c14013c", [0x2414C810, 0x4C14013C]),
    ("3016c8904c160000", [0x3016C890, 0x4C160000]),
    ("c014c8904c1602a6", [0xC014C890, 0x4C1602A6]),
    ("0000080200000000", [0x00000802, 0x00000000, 0x06802000, 0x20580000, 0x0000F018, 0x01801000]),
    ("d01568104014010a", [0xD0156810, 0x4014010A]),
    ("641568104414012a", [0x64156810, 0x4414012A]),
    ("28f6469046860000", [0x28F64690, 0x46860000]),
    ("1000400400000582", [0x10004004, 0x00000582, 0x00100000, 0x20000000, 0x00000839, 0x32060000]),
    ("00000018c0000005", [0x00000018, 0xC0000005, 0x3414D408, 0xA0538A00]),
    ("408002ca01", [0x408002CA]),
    ("80248eac", [0x80248EAC]),
    ("0020001750010003", [0x00200017, 0x50010003, 0xA0000044]),
]
FLAG = [
    ("0020001900045000104e0000", [0x00200019, 0x00045000, 0x104E0000, 0x01D62803]),
    ("002000190004500010560000", [0x00200019, 0x00045000, 0x10560000, 0x01D61803]),
]
JUMP = [
    ("1f1c", [0x60830017, 0x40000000, 0x41F14406]),
    ("4082001740000000", [0x40820017, 0x40000000, 0x41F1440A]),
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
