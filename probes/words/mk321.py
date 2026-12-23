"""Three-hundred-and-twenty-first round: 00010000 e4d40000 ..'s writes, landing at its jump target.

On silicon every packet passes 41629506 and 4405d9c6 once and never 41a29486 (route counters), so
3400b008's br on p13 <- Y:0x2ECE != 0 is not taken and Y:0x2ECE stays 0 (packet-end dumps).  x17
runs 00010000 e4d40000 .. (00010000 e4d40000 00000003 c0000001 00000000 06000000 0000c002, jumping to q - 0x6CB)
with s12, R6 <- 0x20, and 2d25d9cf 20000202's copy then stores 0x20 to Y:0x2ECE.  The word sits at q 0x800
with its two delay nops; the readout sits at its landing, q 0x135.  A fall-through runs into
a halt (no readout).
  s_K   R6 seeded K (0 or 0x55) before the word.
Out: s12, R6, s9, e1, A13 (slots 0 .. 4).  Read 20 bytes.

    python3 -I mk321.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W00010000E4D40000 = [0x00010000, 0xE4D40000, 0x00000003, 0xC0000001, 0x00000000, 0x06000000, 0x0000C002]
AT, LAND = 0x800, 0x800 - 0x6CB


def kit(r6):
    w = K.seeds() + K.asm("rimm R6, #%#x" % r6) + [K.NOP]
    assert len(w) + 3 <= LAND
    w += [0x4020000B | ((AT - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    w += [K.NOP] * (LAND - len(w))
    w += K.out_s(12, 0) + K.out_r(6, 1) + K.out_s(9, 2) + K.out_e(1, 3) + K.out_a(13, 4) + K.asm("x17.halt")
    w += [K.NOP] * (AT - len(w))
    return w + W00010000E4D40000 + [K.NOP, K.NOP] + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, r6 in enumerate((0, 0x55), 1):
            name = "s_%x" % r6
            K.write(out, name, kit(r6))
            f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out321"))
