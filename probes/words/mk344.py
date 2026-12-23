"""Three-hundred-and-forty-fourth round: 00000003 07880000 .. loads through e4, and 609e1017 00000d32 ..'s p6 jump.

Kit 343: 00000003 07880000 1dc90000 20200000 0000c838 31a18020 gave 0xB5B5 on both seed
sets and 0x91 on zero seeds; in the program it loaded 0x480, and x17's state there has e4 0x14E4
(609e1017 00000d32 ..'s R12 + 0x13C2) with Y:0x14E4 = 0x480.  Guess: s7, R4, A4 <- Y:[e4].
  e_K       zero seeds, Y:0x900 <- 0x1234 first, then eK = 0x900 (K 1 .. 15); p all 0.  Out s7,
            R4, A4 (slots 0 .. 2).  Read 12 bytes.  Only e4's file should read 0x1234.
  n_V       as e_4 with Y:0x900 <- V (0x7FFF, 0x8000, 0xFFFF): s7's sign extension.
  t_ecc     mk338's forward frame for 609e1017 00000d32 6001e004 with p6 alone set:
            s9 = 0x3F00 - target (kit 340's dumps fit + 7, + 13 or + 14).  Read 4 bytes.
Wipe first.

    python3 -I mk344.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402
from mk338 import forward  # noqa: E402

W0000000307880000 = [0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020]
W609E101700000D32 = [0x609E1017, 0x00000D32, 0x6001E004]
CELL = 0x900


def load(k, v=0x1234):
    w = zero_seeds() + K.asm("ldi s9, #%d" % (v - 0x10000 if v & 0x8000 else v)) + [K.NOP]
    w += K.store(9, CELL) + [K.NOP] + zero_seeds() + K.asm(*K.p_all(0))
    w += K.asm("lde e%d, #%#x" % (k, CELL)) + [K.NOP] * 3 + W0000000307880000 + [K.NOP] * 3
    return w + K.out_s(7, 0) + K.out_r(4, 1) + K.out_a(4, 2) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("e_%d" % k, load(k), 12) for k in range(1, 16)]
    files += [("n_%x" % v, load(4, v), 12) for v in (0x7FFF, 0x8000, 0xFFFF)]
    files.append(("t_ecc", forward(W609E101700000D32, (6,)), 4))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out344"))
