"""Ninety-ninth round: how many passes does wb's counted jump run?

wb: c0000003 c0000002 b0174000 8080000b 00004000 001e8000 (x03 jr offset 0 on p10 clear; counter
e1 <- e1 - 1 into p10; X:[A11] <- 0, A11 += 1).  x17 runs it once (mk59: e1 = 0x7F8, p all 0).
A run with e1 = 0x80 ended at e1 = 0xFFFF, as if it looped until the count went negative.
w0: 9c034359 00080595 52000110 0000002c, the bundle that ran just before it there.
Each file: seeds, p all 0 then p10 = P, e1 = E, A11 = 0x100; [w0]; wb, two nops; slots 0..2 =
e1, A11, p10 (12 bytes).  Pass count = E - e1 (mod 0x10000) = A11 - 0x100.
  e3_p0, e3_p1, e80_p0, w0_e80_p0

    python3 -I mk99.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W0 = [0x9C034359, 0x00080595, 0x52000110, 0x0000002C]
WB = [0xC0000003, 0xC0000002, 0xB0174000, 0x8080000B, 0x00004000, 0x001E8000]
CASES = (("e3_p0", 3, 0, False), ("e3_p1", 3, 1, False), ("e80_p0", 0x80, 0, False), ("w0_e80_p0", 0x80, 0, True))


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(e1, p10, w0):
    pre = K.p_all(0) + (["x18.pset p10"] if p10 else [])
    w = K.seeds() + K.asm(*pre) + K.asm("lde e1, #%#x" % e1, "lda A11, #0x100") + [K.NOP, K.NOP]
    w += (W0 if w0 else []) + WB + [K.NOP, K.NOP, K.NOP, K.NOP] + copy_e(1, 4)
    return w + K.out_a(11, 1) + K.out_p(10, 2) + K.out_s(4, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, e1, p10, w0) in enumerate(CASES, 1):
            K.write(out, name, kit(e1, p10, w0))
            f.write("%d %s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out99"))
