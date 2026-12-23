"""Two-hundred-and-ninety-eighth round: 00c5d899 02142000 ..'s p4 against memory at A12.

Kit 297: 00c5d899 02142000 .. writes s6 <- e1 (old) and e1 <- 0x2EC4; its p4 ignores e1 and follows A12 (1: 0;
2, 0x2C0: 1).  18c5daf7 c00e0000 .. sets A12 1 every pass, so for the exit to differ per pass p4 likely tests
memory at A12.  X:A and Y:A planted (the same value) before the seeds; kit 294's state otherwise.
Kit 216's frame, OUT 0x180.  Read 276 bytes.
  a1_v0 a1_v1 a1_v2 a1_vffff   A12 1, X:1 = Y:1 = 0 / 1 / 2 / 0xFFFF
  a2_v0                        A12 2, X:2 = Y:2 = 0

    python3 -I mk298.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk216  # noqa: E402
import mk275  # noqa: E402
from mk255 import XST  # noqa: E402
from mk285 import PP  # noqa: E402
from mk294 import PLANT, ST, W75  # noqa: E402


def planted(a, v):
    plant = K.asm("lda A1, #0x%x" % a, "ldi s3, #0x%x" % v) + [K.NOP] + XST + [K.NOP]
    plant += K.asm("ldi s11, #0x%x" % v) + [K.NOP] + K.store(11, a) + [K.NOP]
    for ya, yv in PLANT:
        plant += K.asm("ldi s11, #0x%x" % yv) + [K.NOP] + K.store(11, ya) + [K.NOP]
    seeds = K.seeds
    K.seeds, mk216.OUT = (lambda: plant + seeds()), 0x180
    try:
        return mk216.frame(W75, ps=PP, over=ST + ("lda A12, #%d" % a,))
    finally:
        K.seeds, mk216.OUT = seeds, 0x100


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("a1_v%x" % v, planted(1, v)) for v in (0, 1, 2, 0xFFFF)] + [("a2_v0", planted(2, 0))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out298"))
