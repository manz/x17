"""Three-hundred-and-forty-third round: 00000003 07880000 ..'s jump on p6, and where its 0xB5B5 comes from.

Kit 342: 00000003 07880000 1dc90000 20200000 0000c838 31a18020 with p6 clear writes
s7 <- 0xFFB5B5, R4 and A4 <- 0xB5B5 and p8 <- 1 from both seed sets; with p6 set it lands 470 ..
482 bundles on in census.py's dump (A4 still 0xB5B5).
  t_ee4     mk338's forward frame (word at q 0x100, s9 += 1 from 0x200 to 0x3F00), p6 alone
            set: s9 = 0x3F00 - target.  Read 4 bytes.
  y_A       gen.py seeds, p all 0, Y:A <- 0x1234 first (A from the word's fields), then the word;
            out s7, R4 (slots 0, 1).  Read 8 bytes.  s7 0x1234 names the cell.
Wipe first.

    python3 -I mk343.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk338 import forward  # noqa: E402

WORD = [0x00000003, 0x07880000, 0x1DC90000, 0x20200000, 0x0000C838, 0x31A18020]
CELLS = (0x0838, 0x1DC9, 0x0788, 0x0C83, 0x1A18, 0x0802, 0x1838, 0x0E4, 0x3838)


def cell(a):
    w = K.seeds() + K.asm("ldi s9, #0x1234") + [K.NOP] + K.store(9, a) + [K.NOP]
    w += K.seeds() + K.asm(*K.p_all(0)) + [K.NOP] + WORD + [K.NOP] * 3
    return w + K.out_s(7, 0) + K.out_r(4, 1) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("t_ee4", forward(WORD, (6,)), 4)] + [("y_%x" % a, cell(a), 8) for a in CELLS]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out343"))
