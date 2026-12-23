"""Three-hundred-and-twenty-second round: 00010000 e4d40000 .. with its delay slots, then 4405d9c6 .. 81ac0d2c.

Kit 321: 00010000 e4d40000 .. jumps to q - 0x6CB and writes s12, R6 <- 0x20, as x17.  On silicon every packet
still passes 4405d9c6 and never 41a29486, and Y:0x2ECE stays 0 at packet ends, so x17's chain
(2d25d9cf 20000202's st.y copies R6 to Y:0x2ECE in the delay slot, 4180022a reloads it, 81ac0d2c p13 <- R6 != 0,
3400b008 br on p13 to 41a29486) breaks somewhere.  Words at q 0x800: 0x1A88, 2d25d9cf 20000202 (2d25d9cf
20000202), 42400628; landing at q 0x135.  Y:0x2ECE seeded 0x77 first.
  d     landing: readout only.
  t     landing: 4405d9c6, 4180022a, 81ac0d2c, then the readout.
Out: R6, s9, s12, Y:0x2ECE, p13 (slots 0 .. 4).  Read 20 bytes.

    python3 -I mk322.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

BODY = [0x00010000, 0xE4D40000, 0x00000003, 0xC0000001, 0x00000000, 0x06000000, 0x0000C002,
        0x2D25D9CF, 0x20000202, 0x42400628]
TEST = [0x4405D9C6, 0x4180022A, 0x81AC0D2C]
AT, LAND = 0x800, 0x800 - 0x6CB
YW = 0x2ECE


def readout():
    w = K.out_r(6, 0) + K.out_s(9, 1) + K.out_s(12, 2) + K.out_p(13, 4)
    w += K.asm("lde e1, #%#x" % YW) + [K.NOP] * 7 + K.asm("ldy s9, e1") + [K.NOP, K.NOP] + K.out_s(9, 3)
    return w + K.asm("x17.halt")


def kit(test):
    w = K.seeds() + K.asm("ldi s9, #0x77") + [K.NOP] + K.store(9, YW) + [K.NOP]
    w += K.asm(*K.p_all(0)) + K.asm("ldi s9, #0x923") + [K.NOP]
    assert len(w) + 3 <= LAND
    w += [0x4020000B | ((AT - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    w += [K.NOP] * (LAND - len(w))
    w += (TEST if test else []) + [K.NOP] * 3 + readout()
    w += [K.NOP] * (AT - len(w))
    return w + BODY + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, test) in enumerate((("d", False), ("t", True)), 1):
            K.write(out, name, kit(test))
            f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out322"))
