"""Two-hundredth round: 70848017 43000140 ..'s word 70848017 43000140 41fb4644, split by p and by R2.

Kit 199: with x17's p at 70848017 43000140 .. (p0..p6, p8, p10, p12..p14) the ladder left the low way
(s9 0xB, s3 / s4 1: a jump back after two slots) and the 69-slot frame hung; with p all 0 the
frame completed and wrote R2 0xEF60, A9 0x3272 (seeds R2 0x3002, A9 0x290).
  lad_none   the ladder, p all 0.  20 bytes.
  lad_pK     the ladder, only pK set, K in kit 199's p.  20 bytes each.
  r1234      the 69-slot readout, p all 0, R2 0x1234.  276 bytes.
  r0         the 69-slot readout, p all 0, R2 0, A9 0.  276 bytes.
  far0       the 69-slot readout, p all 0, e3 0x5000 / e4 0x1234.  276 bytes.

    python3 -I mk200.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk184 import FAR, full  # noqa: E402
from mk199 import PROG_P, WORD  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    mk180.WORD = WORD  # mk180.lad reads its module's WORD
    files = [("lad_none", mk180.lad(0, ()), 20)]
    files += [("lad_p%d" % k, mk180.lad(0, (k,)), 20) for k in PROG_P]
    files += [
        ("r1234", full(WORD, 0, (), ("rimm R2, #0x1234",)), 276),
        ("r0", full(WORD, 0, (), ("rimm R2, #0x0", "lda A9, #0x0")), 276),
        ("far0", full(WORD, 0, (), FAR), 276),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out200"))
