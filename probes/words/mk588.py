"""Five-hundred-and-eighty-eighth round: a run of words, the short windows' overlap.

Silicon's X after packets 0 and 1 (runs/xfull_L1, L2) keeps 0x780..0x83F at 0 and the tables at
0xC81 and 0x18C0; x17 writes 1s and clears them: its R3 runs off as 2 * R3 + 0x40.
  w<qqqq>_<f><p>: the word, frame f, p all p, with kit 587's readout of e1, s13 and s14.
  c<qqqq>_<n>: the word n times over, frame A: what it steps.
Read 292 bytes, .stream files beside.  Wipe first.

    python3 -I mk588.py [OUTDIR]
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
from mk587 import SEED, SHOW  # noqa: E402

WORDS = [
    ("1d76", [0x00000396, 0x93100008, 0x6609E012]),
    ("1d79", [0x0680000E, 0x20156200]),
    ("1d7b", [0x00000010, 0xA0064240]),
    ("80a0001801430001", [0x80A00018, 0x01430001, 0x00028000, 0x0C528000]),
    ("090001c31e040028", [0x090001C3, 0x1E040028, 0x18040000, 0x00200000, 0x00000000, 0x80004030]),
    ("c0960017100500a0", [0xC0960017, 0x100500A0, 0x40000110]),
    ("80000018a1040001000000e5", [0x80000018, 0xA1040001, 0x000000E5, 0x40512180]),
    ("9400001701042205", [0x94000017, 0x01042205, 0xC0200000]),
    ("14a00012a0000005", [0x14A00012, 0xA0000005]),
    ("1ca00012a0000001", [0x1CA00012, 0xA0000001]),
    ("9ca00012a0000003", [0x9CA00012, 0xA0000003]),
    ("10a00012a0000003", [0x10A00012, 0xA0000003]),
    ("10200012a0000002", [0x10200012, 0xA0000002]),
    ("012000190a028001", [0x01200019, 0x0A028001, 0x00003000, 0x60518B02]),
    ("1080001908028002", [0x10800019, 0x08028002, 0x00003000, 0x61540080]),
    ("a0000004000005820006000000280003", [0xA0000004, 0x00000582, 0x00060000, 0x00280003, 0x00102828, 0x09404000]),
    ("0020001900045000104e0000", [0x00200019, 0x00045000, 0x104E0000, 0x01D62803]),
    ("1c000017d802a034", [0x1C000017, 0xD802A034, 0xC0056D40]),
    ("0000000200002000000c156a", [0x00000002, 0x00002000, 0x000C156A, 0x00000006, 0x00142B38, 0x00004200]),
    ("c00000034000f002", [0xC0000003, 0x4000F002, 0x014E1429, 0x00000008, 0x00002830, 0x00040C02]),
    ("000001e220002000", [0x000001E2, 0x20002000, 0x00081969, 0x00000004, 0x5E880580, 0x00000642]),
    ("1e20001880005aa0", [0x1E200018, 0x80005AA0, 0x00500E2B, 0xC0742C39]),
    ("1f0c", [0x9884B9F9, 0x3F9C0002, 0x80D40001, 0xC0050001]),
    ("9e00001990040975", [0x9E000019, 0x90040975, 0x00D60000, 0x00058030]),
    ("08000012a00105a1", [0x08000012, 0xA00105A1]),
    ("28406012a0020595", [0x28406012, 0xA0020595]),
    ("ac406012a0000005", [0xAC406012, 0xA0000005]),
    ("08406012a0000001", [0x08406012, 0xA0000001]),
    ("1f1c", [0x60830017, 0x40000000, 0x41F14406]),
    ("9c406012a0000003", [0x9C406012, 0xA0000003]),
    ("10406012a0000002", [0x10406012, 0xA0000002]),
]


def frame(w, shift, p):
    return ENABLE + DELAY + mk463.kit(SEED + w + SHOW, shift, p)


def rows():
    out = [("w%s_%s%d" % (q, f, p), frame(w, f == "B", p)) for q, w in WORDS for f in "AB" for p in (0, 1)]
    return out + [("c%s_%d" % (q, n), frame(w * n, False, 0)) for q, w in WORDS for n in (2, 3)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PAT)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out588"))
