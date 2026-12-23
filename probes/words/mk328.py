"""Three-hundred-and-twenty-eighth round: what 000001c0 ccf00318 .. writes to p2.

Silicon, packet 0, at 0bcd20b2 23b80068: e11 0x30 (one a2000010 be07636d step from 0x31); x17 counts e11 down the
a2000010 be07636d .. 000001c0 ccf00318 .. to 484009eb .. 043cd808 loop to 0xFFFF.  x17 runs 000001c0 ccf00318 .. (000001c0 ccf00318 00008243
20000001 02000060 00200008 00000000, jumping q - 0xCC4) generically, with p2 1 -> 0, so 484009eb
(jmp on !p2) takes the loop.  The word sits at q 0xD00 with two delay nops; the readout sits
at its landing, q 0xD00 - 0xCC4 = 0x3C.  A fall-through halts with no readout.
  p_P   p1 .. p15 all P (0 or 1) first.
Out p2, e3, R1 (slots 0 .. 2).  Read 12 bytes.

    python3 -I mk328.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W000001C0CCF00318 = [0x000001C0, 0xCCF00318, 0x00008243, 0x20000001, 0x02000060, 0x00200008, 0x00000000]
AT = 0xD00
LAND = AT - 0xCC4


def kit(p):
    w = [0x4020000B | (0x100 & 0xFFFF) << 5, K.NOP, K.NOP]
    w += [K.NOP] * (LAND - len(w))
    w += K.out_p(2, 0) + K.out_e(3, 1) + K.out_r(1, 2) + K.asm("x17.halt")
    assert len(w) <= 0x103
    w += [K.NOP] * (0x103 - len(w))
    w += K.seeds() + K.asm(*K.p_all(p)) + [K.NOP]
    w += [0x4020000B | ((AT - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    w += [K.NOP] * (AT - len(w))
    return w + W000001C0CCF00318 + [K.NOP, K.NOP] + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, p in enumerate((0, 1), 1):
            name = "p_%d" % p
            K.write(out, name, kit(p))
            f.write("%d %s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out328"))
