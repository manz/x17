"""Two-hundred-and-fifty-fifth round: 00000122 00000108 ..'s s7 <- X[A12 + d]?

Kit 254: Y around A12 left s7.  X planted around A12 with 0x2200 + i through fact 1330's word
(42229314 0a200738: X:[A1] <- s3, then A1 <- #0x1498, s1 written), first in the frame; the seeds
restore A1, s1, s3 after.  Kit 216's frame (OUT 0x1C0), p prog.  Read 276 bytes.
  x50c    A12 0x50C, X:0x504 .. 0x513 <- 0x2200 .. 0x220F
  x2c0    A12 at its seed 0x2C0, X:0x2B8 .. 0x2C7 <- 0x2200 .. 0x220F
s7 0x22xx names d = xx - 8; s7 unmoved: a farther address or no memory read.

    python3 -I mk255.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk216  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import W0000012200000108  # noqa: E402

XST = [0x42229314, 0x0A200738]


def planted(base, over=()):
    plant = []
    for i in range(16):
        plant += K.asm("lda A1, #0x%x" % (base + i), "ldi s3, #0x%x" % (0x2200 + i)) + [K.NOP]
        plant += XST + [K.NOP]
    seeds = K.seeds
    K.seeds, mk216.OUT = (lambda: plant + seeds()), 0x1C0
    try:
        return frame(W0000012200000108, over=over)
    finally:
        K.seeds, mk216.OUT = seeds, 0x100


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("x50c", planted(0x504, ("lda A12, #0x50c",))), ("x2c0", planted(0x2B8)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out255"))
