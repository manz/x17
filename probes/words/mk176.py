"""Hundred-and-seventy-sixth round: which A pair 01768800 00580098 ..'s group sums into A8 (1397), and 45e001eb's landing.

Kit 175 on silicon: A8 <- 0x540 from A_k = 0x200 + 0x10 k, 0x880 from 0x300 + 0x20 k, 0 with A all
0; s / e / R inert.  Twice A10, or A9 + A11, A5 + A15, A6 + A14, A7 + A13 (k + k' = 20).
w914_bits: kit 174's w914 frame with A_k = 1 << k (A8 1, A12 0x480 as before); slots A8, A12.
Read 8 bytes.  The pair's bits are A8's.
w8f9_abs: kit 175's ladder (word at J = 0x400, high ladder to J + 0x200, s12 3; fall-through s12 2),
with the frame moved past an absolute ladder: q 0 jumps to the setup at 0x80, q 3..0x78 count
(s12 1, landing q = 0x78 - s9).  Mode 15 to absolute 0xF: s12 1, s9 0x69.
Slots 0..3 = s3, s4, s9, s12.  Read 16 bytes.

    python3 -I mk176.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk174 import PROG_P, W0176880000580098  # noqa: E402
from mk175 import E0, R0, S0, jmp17, seeds  # noqa: E402

J = 0x400
HI = J + 0x200
SETUP = 0x80
LOW_END = 0x78


def w914_bits():
    pre = ["lda A12, #0x480", "lda A8, #1", *K.p_all(0), *["x18.pset p%d" % k for k in PROG_P]]
    w = seeds(S0, E0, lambda k: 1 << k, R0) + K.asm(*pre) + [K.NOP, K.NOP]
    j = len(w)
    w += W0176880000580098 + [K.NOP] * (j + 0x20 - len(w) - len(W0176880000580098))
    return w + K.out_a(8, 0) + K.out_a(12, 1)


def w8f9_abs():
    inc = K.asm("alu s9, s9, s14, #0x1")[0]
    readout = HI + 8
    w = jmp17(SETUP)
    w += [inc] * (LOW_END - len(w))
    w += K.asm("ldi s12, #1")
    w += jmp17(readout - len(w))
    w += [K.NOP] * (SETUP - len(w))
    pre = ["ldi s3, #0", "ldi s4, #0", "ldi s9, #0", "ldi s12, #0", "ldi s14, #1"]
    pre += [*K.p_all(0), *["x18.pset p%d" % k for k in PROG_P]]
    w += K.seeds() + K.asm(*pre) + [K.NOP, K.NOP]
    w += jmp17(J - len(w))
    w += [K.NOP] * (J - len(w))
    w += [0x4400040D, 0x45E001EB] + K.asm("ldi s3, #1") + K.asm("ldi s4, #1") + K.asm("ldi s12, #2")
    w += jmp17(readout - len(w))
    w += [K.NOP] * (J + 8 - len(w))
    w += [inc] * (HI - len(w))
    w += K.asm("ldi s12, #3")
    w += jmp17(readout - len(w))
    w += [K.NOP] * (readout - len(w))
    return w + K.out_s(3, 0) + K.out_s(4, 1) + K.out_s(9, 2) + K.out_s(12, 3)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        K.write(out, "w0176880000580098_bits", w914_bits())
        f.write("1 w914_bits one 8\n")
        K.write(out, "w4400040d_abs", w8f9_abs())
        f.write("2 w8f9_abs one 16\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out176"))
