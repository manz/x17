"""Hundred-and-eighty-sixth round: the x17 4c054e17 c037281e 81699200 x17 traps on (AAC 0xA95).

Past 1404 x17 runs 0xA28 / 0xA2C / 0xA2D / 0xA31, 0xA32's 7-syllable jump to 0xA92 (slots 0xA39,
0xA3B), 0xA92 lde e8 #0x64, 0xA93 (e9 <- 0x3FE), then traps here.  Kit 184's frames:
  lad      the ladder, p prog.  20 bytes.
  full     the 69-slot readout, p prog.  276 bytes.
  p0       the 69-slot readout, p all 0.  276 bytes.
  far      the 69-slot readout, p prog, e3 0x5000 / e4 0x1234.  276 bytes.
prog: x17's p at 0xA95 (p0..p4, p6, p8, p10, p12..p14).

    python3 -I mk186.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk184 import FAR, full  # noqa: E402

WORD = [0x4C054E17, 0xC037281E, 0x81699200]
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)


def main(out):
    os.makedirs(out, exist_ok=True)
    mk180.WORD = WORD  # mk180.lad reads its module's WORD
    files = (("lad", mk180.lad(0, PROG_P), 20), ("full", full(WORD, 0, PROG_P), 276),
             ("p0", full(WORD, 0, ()), 276), ("far", full(WORD, 0, PROG_P, FAR), 276))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out186"))
