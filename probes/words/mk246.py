"""Two-hundred-and-forty-sixth round: the repeat in the band fill.

Kit 245: 0x177C stores s3 at Y[e10], one line.  With a marker after every word of the chain
0x1770 .. 0x177C the fill past 0x2A70 was lost and only the marker after 0x1777 ran 3 times; that
marker sat at 0x1770 + 0xC, where 0x177C sits in the program.  So a repeat with a fixed end, armed
by 0x1770 (which hung kits 212 / 213 when the readout followed it), fits.  Here 0x1770 is followed
by twelve one-syllable markers at q + 3 .. q + 14 (R2, R4 .. R10, R12 .. R15 += 1; R1 0x2A70, R3,
R11 untouched): the counts show the repeat's start, end and count.  Kit 243's frame; read 0x2A70.
Read 276 bytes.
  lay_pre     kit 243's preset (e7 4, e10 4, e12 0, e14 0, R1 0x2A70, R11 0, s3 0x55)
  lay_e12_5   the same, e12 5
  lay_e14_5   the same, e14 5
  lay_e7_9    the same, e7 9

    python3 -I mk246.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk212 import W1770  # noqa: E402
from mk214 import inc  # noqa: E402
from mk243 import PRESET, run  # noqa: E402

MARKS = (2, 4, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15)


def main(out):
    os.makedirs(out, exist_ok=True)
    words = W1770 + [inc(k) for k in MARKS]
    files = (
        ("lay_pre", run(words, PRESET, 0x2A70)),
        ("lay_e12_5", run(words, PRESET + ("lde e12, #5",), 0x2A70)),
        ("lay_e14_5", run(words, PRESET + ("lde e14, #5",), 0x2A70)),
        ("lay_e7_9", run(words, PRESET + ("lde e7, #9",), 0x2A70)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out246"))
