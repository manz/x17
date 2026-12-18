"""Seventy-second round: is an AAC decoder's br at 0x78E predicated on p1 alone?

043c0008 (br #0x1, #0x780: p1, q + 0x780, two delay slots).  In the decoder silicon falls through
with p1 = 1 where x17 takes it; entering it, silicon e4 = 1 and A3 = 0x31, x17 e4 = 0x12A6, A3 1.
Each file sets p all 0 (then p1 as named), e4 and A3, runs the br and two nops.  The fall-through
stores 1 to slot 0; the target, at the br's q + 0x780, stores 2 to slot 1.  Slots preset 0x5A5A.
Taken: slot 0 = 0x5A5A, slot 1 = 2; not taken: 1, 2.  4-byte outputs.
  br_p1_e4_1, br_p1_e4_12a6, br_p1_e4_0 (A3 0x31), br_p0_e4_1 (control, p1 = 0)

    python3 -I mk72.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

BR = 0x043C0008


def kit(p1, e4):
    w = K.seeds() + K.asm("ldi s9, #0x5a5a") + K.store(9, K.YOUT) + K.store(9, K.YOUT + 1)
    w += K.asm(*K.p_all(0)) + (K.asm("x18.pset p1") if p1 else [])
    w += K.asm("lde e4, #%#x" % e4, "lda A3, #0x31", "ldi s9, #1") + [K.NOP, K.NOP]
    q = len(w)
    w += [BR, K.NOP, K.NOP] + K.store(9, K.YOUT)
    w += [K.NOP] * (q + 0x780 - len(w))
    return w + K.asm("ldi s9, #2") + [K.NOP] + K.store(9, K.YOUT + 1) + [K.NOP]


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("br_p1_e4_1", 1, 1), ("br_p1_e4_12a6", 1, 0x12A6), ("br_p1_e4_0", 1, 0), ("br_p0_e4_1", 0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, p1, e4) in enumerate(files, 1):
            K.write(out, name, kit(p1, e4))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out72"))
