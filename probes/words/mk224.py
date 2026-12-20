"""Two-hundred-and-twenty-fourth round: who steps e3 / e12 per band, and AAC 0xB1B.

Silicon per pass: e3 += width, e12 <- e3 - 0x480 - 1 (end line), e10 <- 0x2A70 + e12, between
0x1760 and the next 0xAA6.  0x1765 .. 0x176E don't (kit 220).  Kits 214 / 215 ran 0x1770 ..
0x1786 with e12 out of the readout and every seed 0x10k0-ish: 0x1770 / 0x177A's "e10 += 0x20"
(0x10A0 -> 0x10C0) is also "e10 <- e12" (seed 0x10C0).  Here: e3 0x480, e7 4, e12 0x123, e10 0,
R3 0, then the word, then rop e11 <- e12 (40201787), kit 216's frame (markers, readout).  m177d
is 0x177D with f15 10 (the copy is its first slot).  And x17 now stops at 0xB1B's x03 (1c833543
00000140 18008000 c0800000 00004838 30310000), 0xB0E / 0xB14's landing; x17's p there: p0,
p3..p6, p8, p10, p12..p14.  Read 276 bytes.
  b_1770 b_1773 b_1777 b_177a b_177c m177d b_1784 b_1786   the band state, that word
  b1b_prog   0xB1B, x17's p
  b1b_p0     0xB1B, p all 0
  b1b_e0     0xB1B, p all 0, e1 .. e15 0

    python3 -I mk224.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import PROG_P, W1770  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk216 import M177D, frame  # noqa: E402
from mk218 import P_B0E  # noqa: E402
from mk220 import E11_E12  # noqa: E402

WB1B = [0x1C833543, 0x00000140, 0x18008000, 0xC0800000, 0x00004838, 0x30310000]
BAND = ("lde e3, #0x480", "lde e7, #4", "lde e12, #0x123", "lde e10, #0")


def main(out):
    os.makedirs(out, exist_ok=True)
    words = dict(WORDS)
    band = [
        ("b_1770", W1770), ("b_1773", words["w1773"]), ("b_1777", words["w1777"]),
        ("b_177a", words["w177a"]), ("b_177c", words["w177c"]), ("m177d", M177D),
        ("b_1784", words["w1784"]), ("b_1786", words["w1786"]),
    ]
    files = [(name, frame(w + [E11_E12], ps=PROG_P, over=BAND)) for name, w in band]
    files += [
        ("b1b_prog", frame(WB1B, ps=P_B0E)),
        ("b1b_p0", frame(WB1B, ps=())),
        ("b1b_e0", frame(WB1B, ps=(), over=tuple("lde e%d, #0" % k for k in range(1, 16)))),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out224"))
