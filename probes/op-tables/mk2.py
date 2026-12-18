"""Follow-up to mk.py: what the op tables left open.

six_w1:   x19.alu mode 0xE op 16 (a << 6) at a = s14 = 1, w1[23:20] = 0..15, each at p1 = 0
          and 1 (64 cases, two slots each): s12 then p1.  Is the 6 w1[23:20]?
six_<w>_<b>: the same bundle at a = 1, p1 = 1, with bit b of syllable w flipped: s12.
pcf_NN:   pcond fn NN (0..21): p3 by (preset, R1, A9), 16 cases.  Fit so far: agu_xr(fn, A9, R1) > 0.
c3n_NN:   x18 class 011 code NN under op 7 (b = s0) at a in C3N_A times n in C3N_N: s10.
aa_NN:    x02.aa fn NN (16..31), A10 <- agu_xr(fn, x, r), A11 <- the second write, with
          A<w3[9:5]> = A3 = y, x = A10, r = R5: A10 then A11 a case.

    python3 -I mk2.py [OUTDIR]
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402
import mk  # noqa: E402

SIX = list(mk.X19E)
SIX[0] = mk.setf(SIX[0], 5, 5, 16)
PCF_CASES = [(p, r, a) for p in (0, 1) for r, a in ((0, 0), (1, 0), (0, 1), (0xFFFF, 0), (0, 0xFFFF), (0x7FFF, 1),
                                                      (0x8000, 0), (0x100, 0x100))]
C3N_A = [0x123456, -0x123456, 0x800000, 0x7FFFFF, 1, -1]
C3N_N = [0, 1, 4, 9]
C3N_CODES = [0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x07, 0x0A, 0x0C, 0x0F, 0x10, 0x11, 0x12, 0x13, 0x14, 0x15,
             0x16, 0x18, 0x1A, 0x1B, 0x1C, 0x1D, 0x1F, 0x23, 0x24, 0x25, 0x27, 0x28, 0x29, 0x2B, 0x2E, 0x2F,
             0x33, 0x34, 0x35, 0x3A, 0x3C, 0x3E]
AA = [0x00000002, 0x00000000, 0x00940000, (0x00002C0A & ~(0x1F << 5)) | 3 << 5, 0x00000000, 5 << 22]
AA_CASES = [(0x2A0, 0x100, 0), (0x2A0, 0, 0), (0x1001, 0x0FFF, 0x10), (0xFFFE, 2, 1), (0x8000, 0x8000, 0x7FFF),
            (3, 0xFFFF, 0xFFF0), (0x1234, 0x4321, 0x100), (0x7FFF, 0x7FFF, 0x8000)]


def pset(k, v):
    return K.asm("%s p%d" % ("x18.pset" if v else "x18.pclr", k))


def six_w1():
    w = K.seeds()
    for k in range(32):
        v, p = k >> 1, k & 1
        b = list(SIX)
        b[1] = mk.setf(b[1], 20, 4, v)
        w += K.asm("ldi s14, #1", "ldi s12, #0x5A5") + pset(1, p) + [K.NOP, K.NOP] + b + [K.NOP, K.NOP]
        w += K.out_s(12, 2 * k) + K.out_p(1, 2 * k + 1)
    return w


def six_flip(syl, bit):
    b = list(SIX)
    b[syl] ^= 1 << bit
    w = K.seeds() + K.asm("ldi s14, #1", "ldi s12, #0x5A5") + pset(1, 1) + [K.NOP, K.NOP] + b + [K.NOP, K.NOP]
    return w + K.out_s(12, 0)


def pcf(fn):
    w = K.seeds()
    h = mk.setf(mk.PCOND, 7, 5, fn)
    for k, (p, r, a) in enumerate(PCF_CASES):
        w += K.asm("rimm R1, #%#x" % r, "lda A9, #%#x" % a) + pset(3, p) + [K.NOP, K.NOP, h, K.NOP, K.NOP]
        w += K.out_p(3, k)
    return w


def c3n(code):
    w = K.seeds()
    k = 0
    for a in C3N_A:
        for n in C3N_N:
            b = list(mk.C3)
            b[0] = mk.setf(b[0], 25, 6, code)
            b[2] = mk.setf(b[2], 6, 4, n)
            w += K.asm(*K.load24(10, a)) + [K.NOP, K.NOP] + b + [K.NOP, K.NOP] + K.out_s(10, k)
            k += 1
    return w


def aa(fn):
    w = K.seeds()
    b = list(AA)
    b[2] = mk.setf(b[2], 22, 5, fn)
    for k, (x, y, r) in enumerate(AA_CASES):
        w += K.asm("lda A10, #%#x" % x, "lda A3, #%#x" % y, "rimm R5, #%#x" % r) + [K.NOP, K.NOP] + b + [K.NOP, K.NOP]
        w += K.out_a(10, 2 * k) + K.out_a(11, 2 * k + 1)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    K.write(out, "six_w1", six_w1())
    for syl in (1, 2, 3):
        for bit in range(32):
            K.write(out, "six_%d_%02d" % (syl, bit), six_flip(syl, bit))
    for fn in range(22):
        K.write(out, "pcf_%02d" % fn, pcf(fn))
    for code in C3N_CODES:
        K.write(out, "c3n_%02x" % code, c3n(code))
    for fn in range(16, 32):
        K.write(out, "aa_%02d" % fn, aa(fn))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out2"))
