"""Hundred-and-seventy-fifth round: where 01768800 00580098 ..'s A8 comes from (1397), and where 4400040d / 45e001eb go.

Kit 174 on silicon: the 01768800 00580098 .. group (the 7-syllable, 00000017 77018000 .. x17.ms, 81248eac pcond) took A8 1 -> 0x540
from kitlib's seeds (A_k 0x200 + 0x10 k, A12 0x480); the program reads A8 0 at 00000016 01181848 ...  0x540 fits
A10 + A10, A5 + A15, A9 + A11 and more, or a Y cell.  w8f9 did not complete.
w914_*: kit 174's w914 frame with other seeds; slots 0..2 = A8, A12, e3.  Read 12 bytes.
  w914_a     s / e / R as kitlib's, A_k = 0x300 + 0x20 k (A12 0x480, A8 1)
  w914_a0    s / e / R as kitlib's, A all 0 but A12 0x480, A8 1
  w914_ser   A as kit 174's, s_k = 0x200 k + 0x45, e_k = 0x2000 + 0x20 k, R_k = 0x5000 + 2 k
w8f9_lad: 4400040d ptst p1 + 0x8FA jmp mode 15 p1 +0xF at J = 0x400 in kit 173's increment ladder
(alu s9 += s14), slots ldi s3, #1; ldi s4, #1; fall-through s12 <- 2.
  low   [P, J - 8) -> s12 1, landing q = J - 8 - s9
  high  [J + 8, J + 0x200) -> s12 3, landing q = J + 0x200 - s9 (q + 0xF: s9 0x1F0)
Slots 0..3 = s3, s4, s9, s12.  Read 16 bytes.

    python3 -I mk175.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk174 import PROG_P, W0176880000580098  # noqa: E402

J = 0x400
HI = J + 0x200


def seeds(s, e, a, r):
    lines = []
    for k in range(1, 16):
        lines += ["ldi s%d, #%#x" % (k, s(k)), "lde e%d, #%#x" % (k, e(k)), "lda A%d, #%#x" % (k, a(k)),
                  "rimm R%d, #%#x" % (k, r(k))]
    return K.asm(*lines)


def S0(k):
    return 0x100 * k + 0x23


def E0(k):
    return 0x1000 + 0x10 * k


def A0(k):
    return 0x200 + 0x10 * k


def R0(k):
    return 0x3000 + k


VARIANTS = (
    ("w0176880000580098_a", (S0, E0, lambda k: 0x300 + 0x20 * k, R0)),
    ("w0176880000580098_a0", (S0, E0, lambda _k: 0, R0)),
    ("w0176880000580098_ser", (lambda k: 0x200 * k + 0x45, lambda k: 0x2000 + 0x20 * k, A0, lambda k: 0x5000 + 2 * k)),
)


def w914(fns):
    pre = ["lda A12, #0x480", "lda A8, #1", *K.p_all(0), *["x18.pset p%d" % k for k in PROG_P]]
    w = seeds(*fns) + K.asm(*pre) + [K.NOP, K.NOP]
    j = len(w)
    w += W0176880000580098 + [K.NOP] * (j + 0x20 - len(w) - len(W0176880000580098))
    return w + K.out_a(8, 0) + K.out_a(12, 1) + K.out_e(3, 2)


def jmp17(off):
    """1248's mode 17: always to q + imm (16 bits), two slots."""
    assert 0 < off < 0x8000
    return [0x4000000B | 17 << 21 | off << 5, K.NOP, K.NOP]


def w8f9_lad():
    pre = ["ldi s3, #0", "ldi s4, #0", "ldi s9, #0", "ldi s12, #0", "ldi s14, #1"]
    pre += [*K.p_all(0), *["x18.pset p%d" % k for k in PROG_P]]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP]
    w += jmp17(J - len(w))
    inc = K.asm("alu s9, s9, s14, #0x1")[0]
    readout = HI + 8
    w += [inc] * (J - 8 - len(w))
    w += K.asm("ldi s12, #1")
    w += jmp17(readout - len(w))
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
        i = 0
        for i, (name, fns) in enumerate(VARIANTS, 1):
            K.write(out, name, w914(fns))
            f.write("%d %s one 12\n" % (i, name))
        K.write(out, "w4400040d_lad", w8f9_lad())
        f.write("%d w8f9_lad one 16\n" % (i + 1))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out175"))
