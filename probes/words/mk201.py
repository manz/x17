"""Two-hundred-and-first round: b0a07fd3 20001200's b0a07fd3 20001200, which x17 reads as e9 <- 0x3FE.

On silicon the routine at 4400040d never reaches 40002cc9 in packet 0: it leaves at or right after
b0a07fd3 20001200 / 4c054e17 c037281e ...  Does this word jump or return?  prog is x17's p at b0a07fd3 20001200: p0..p4, p6, p8,
p10, p12..p14.
  lad       the ladder, p prog.  20 bytes.
  lad_none  the ladder, p all 0.  20 bytes.
  full      the 69-slot readout, p prog.  276 bytes.
  p0        the 69-slot readout, p all 0.  276 bytes.
  e9        the 69-slot readout, p prog, e9 0x2ED3 (the program's).  276 bytes.

    python3 -I mk201.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk184 import full  # noqa: E402

WORD = [0xB0A07FD3, 0x20001200]
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)


def main(out):
    os.makedirs(out, exist_ok=True)
    mk180.WORD = WORD  # mk180.lad reads its module's WORD
    files = (
        ("lad", mk180.lad(0, PROG_P), 20),
        ("lad_none", mk180.lad(0, ()), 20),
        ("full", full(WORD, 0, PROG_P), 276),
        ("p0", full(WORD, 0, ()), 276),
        ("e9", full(WORD, 0, PROG_P, ("lde e9, #0x2ed3",)), 276),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out201"))
