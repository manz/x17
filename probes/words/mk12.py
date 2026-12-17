"""Twelfth round: the x02 mode-1 bundle that sets p1 ahead of the abort stop.

w2080  fffff802 60000007 00002000 80800000 00024808 00000e00: x02, w4 mode 1, p<w2[16:13]> = p1,
       A-slot fn w2[26:22] = 0 on A<w3[4:0]> = A0 with R<w5[25:22]> = R0, no A or R dest, X store
       X:[A1] <- s3 (w5[10:9] = 11).  x17 extends 1243's "fn 0 sets p" to it and writes p1 = 1
       every time; 1243 measured fn 0 only with A4 as source and dest.
       w2080_aA_rR_pP: seeds, A1 = 0x14A4 (X:[0x14A4] = 0x777), s3 = 4, A0 = A, R0 = R, p all P;
       the bundle, the sweep dump, slot 77 = X:[A1] (x03.tap0 through A1).
         A in 0 / 0xFFFF / 0x1480, R in 0 / 1, P in 0 / 1 (see INDEX).
All 312 bytes, one arm.

    python3 -I mk12.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk", os.path.join(HERE, "mk.py"))
MK = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(MK)
SW, FL = MK.SW, MK.FL

W2080 = [0xFFFFF802, 0x60000007, 0x00002000, 0x80800000, 0x00024808, 0x00000E00]
XA = 0x14A4
CASES = ((0, 0, 0), (0xFFFF, 0, 0), (0x1480, 0, 0), (0, 1, 0), (0xFFFF, 1, 0), (0, 0, 1), (0xFFFF, 0, 1))


def regs(a0, r0, p, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0))
    w += K.asm("lda A20, #%#x" % XA, "ldi s9, #0x777", "stx A20, s9", "lda A20, #0x340")
    w += K.asm("lda A1, #%#x" % XA, "ldi s3, #4", "lda A0, #%#x" % a0, "rimm R0, #%d" % r0)
    w += K.asm(*K.p_all(p)) + [K.NOP, K.NOP] + W2080 + [K.NOP, K.NOP] + list(FL.dump())
    return w + K.asm("x03.tap0 s9, #1, s0, s0, s0") + [K.NOP] + K.out_s(9, 77)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (a0, r0, p) in enumerate(CASES, 1):
            name = "w2080_a%x_r%d_p%d" % (a0, r0, p)
            K.write(out, name, regs(a0, r0, p, i))
            f.write("%d %s one 312\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out12"))
