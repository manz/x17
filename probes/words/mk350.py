"""Three-hundred-and-fiftieth round: which e 10946890 4016010b and 8016310b load through.

Kit 349: 10946890 4016010b 10946890 4016010b writes e4 <- R3 + 0x10B1 and A4 <- a seed-dependent value
(0x1011 / 0x145D); 8016310b writes e8 and A12 <- the same seed-dependent value.  Both
look like Y loads; in the program both run with their e pointing at Y:0x13BA.
  c_K       10946890 4016010b: zero seeds, Y:0x900 <- 0x1234, eK = 0x900 (K 1 .. 15).  Out A4, e4.
  d_K       8016310b: the same.  Out A12, e8.
Read 8 bytes.  Wipe first.

    python3 -I mk350.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402

CELL = 0x900
WORDS = {"c": ([0x10946890, 0x4016010B], (4, 4)), "d": ([0x8016310B], (12, 8))}


def kit(word, outs, k):
    w = zero_seeds() + K.asm("ldi s9, #0x1234") + [K.NOP] + K.store(9, CELL) + [K.NOP]
    w += zero_seeds() + K.asm(*K.p_all(0), "lde e%d, #%#x" % (k, CELL)) + [K.NOP] * 3
    w += word + [K.NOP] * 3
    return w + K.out_a(outs[0], 0) + K.out_e(outs[1], 1) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for tag, (word, outs) in WORDS.items():
            for k in range(1, 16):
                i += 1
                K.write(out, "%s_%d" % (tag, k), kit(word, outs, k))
                f.write("%d %s_%d one 8\n" % (i, tag, k))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out350"))
