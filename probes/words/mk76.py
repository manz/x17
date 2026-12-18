"""Seventy-sixth round: does an AAC decoder's 0x20CB jump run its two delay slots?

0x20CB 00000000 00000000 00040000 20000005 00820020 00000012 00000400 (7 syllables) jumps back
(x17: q - 0x1DD0) with 0x20D2 lde e1 / 0x20D3 ytst p1, e1 as its delay slots.  x17 runs them
(p1 <- !Y:[e1][0] = 1); silicon has p1 = 0 after the jump.  Layout:
  q 0       br p0, #0x280 (to the setup), two nops
  q 3..     landing sled (nops) up to 0x1F0, then slot 0 <- p1, slot 1 <- p3, halt
  q 0x280   setup: seeds, Y:0x7F0 <- 0, p all 0; nops to B = 0x1ED0
  q B       the jump; slots: lde e1, #0x7F0; ytst p1, e1 (00000014 02210800); then (not taken)
            slot 2 <- 0x77, halt
  B - 0x1DD0 = 0x100 lies in the sled.  Slots run: slot 0 = 1; skipped: 0.  12 bytes.

    python3 -I mk76.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

JUMP = [0x00000000, 0x00000000, 0x00040000, 0x20000005, 0x00820020, 0x00000012, 0x00000400]
YTST = [0x00000014, 0x02210800]
SETUP, B, MARK = 0x280, 0x1ED0, 0x1F0


def kit():
    w = [0x00000008 | SETUP << 11, K.NOP, K.NOP]
    w += [K.NOP] * (MARK - len(w))
    w += K.out_p(1, 0) + K.out_p(3, 1) + K.asm("x17.halt")
    assert len(w) <= SETUP, hex(len(w))
    w += [K.NOP] * (SETUP - len(w))
    w += K.seeds() + K.asm("ldi s9, #0") + K.store(9, 0x7F0) + K.asm(*K.p_all(0))
    assert len(w) <= B, hex(len(w))
    w += [K.NOP] * (B - len(w))
    w += JUMP + K.asm("lde e1, #0x7f0") + YTST + [K.NOP, K.NOP]
    return w + K.asm("ldi s9, #0x77") + K.out_s(9, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    K.write(out, "j20cb", kit())
    with open(os.path.join(out, "INDEX"), "w") as f:
        f.write("1 j20cb one 12\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out76"))
