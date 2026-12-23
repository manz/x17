"""Two-hundred-and-fifty-fourth round: 00000122 00000108 ..'s s7 <- mem[A12 + d]: d, and X or Y.

Kit 253: only A12 moves 00000122 00000108 ..'s s7 (A12 0x2C0: 0xFFDBC3; 0x50C: 0x283).  Kit 216's frame (OUT
0x1C0), p prog, Y planted around A12 with 0x1100 + i (i = address - base), first in the frame.
Read 276 bytes.
  y50c    A12 0x50C, Y:0x504 .. 0x513 <- a run of words
  y2c0    A12 at its seed 0x2C0, Y:0x2B8 .. 0x2C7 <- a run of words
s7 0x11xx names d = base + xx - A12 and Y; s7 unmoved points at X.

    python3 -I mk254.py [OUTDIR]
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


def planted(base, over=()):
    plant = []
    for i in range(16):
        plant += K.asm("ldi s11, #0x%x" % (0x1100 + i)) + [K.NOP] + K.store(11, base + i) + [K.NOP]
    seeds = K.seeds
    K.seeds, mk216.OUT = (lambda: plant + seeds()), 0x1C0
    try:
        return frame(W0000012200000108, over=over)
    finally:
        K.seeds, mk216.OUT = seeds, 0x100


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("y50c", planted(0x504, ("lda A12, #0x50c",))), ("y2c0", planted(0x2B8)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out254"))
