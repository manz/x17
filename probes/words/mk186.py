"""Hundred-and-eighty-sixth round: the x17 4c054e17 c037281e 81699200 x17 traps on (4c054e17 c037281e ..).

Past 1404 x17 runs 1e000019 500d0603 .. / 4036300a / 86000019 00061214 .. / 4c05d8e6, 0000f800 01800018 .. jump to 60000c86 (slots 0e019014 82600703,
0000000f a0205828), 60000c86 lde e8 #0x64, 0xA93 (e9 <- 0x3FE), then traps here.  Kit 184's frames:
  lad      the ladder, p prog.  20 bytes.
  full     the 69-slot readout, p prog.  276 bytes.
  p0       the 69-slot readout, p all 0.  276 bytes.
  far      the 69-slot readout, p prog, e3 0x5000 / e4 0x1234.  276 bytes.
prog: x17's p at 4c054e17 c037281e .. (p0..p4, p6, p8, p10, p12..p14).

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
