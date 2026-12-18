"""Op tables at eight operand cases each: one file per (table, value), every value of the field.

agu:  x03.agu A10 <- fn w2[26:22] of x = A14, i = {w5[0], w4[31:17]}, r = R5 (w5[25:22] = 5).
      Cases (x, i, r).  Result: A10.
x19e: x19.alu s12 <- mode 0xE (w1[14:11]) op head[9:5] of a = s14, b = s10.  Result: s12.
c3:   x18 class 011 x18.una s10 <- code head[30:25] of a = s10 (b = s0), n = w2[9:6].
      Cases (a, n).  Results: s10, R13.
pcond: pcond p3 <- fn head[11:7] over R1, A9; p3 preset per case.  Result: p3.
Slots: case k of a file at result slot k (two slots a case for c3: s10 at 2k, R13 at 2k + 1).

    python3 -I mk.py [OUTDIR]
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import kitlib as K  # noqa: E402

AGU = [0x00000003, 0x00000002, 0x0140E000, 0x0400280E, 0x00006838, 0x00140102 | 5 << 22]
X19E = [0x000006F9, (0x0C6A5808 & ~(0xF << 11)) | 0xE << 11, 0x003BC101, 0x81E18008]
C3 = [0x1C000018, 0x00038A00, 0x00004028, 0x61D53E85]
PCOND = 0x80629F2C

AGU_CASES = [(0x2E0, 0, 0), (0x2E0, 3, 0x10), (0x1234, 0x10, 0x100), (0x8000, 1, 0xFFFF), (0xFFFF, 2, 1),
             (0, 0, 0x8001), (0x7FFF, 0x7FFF, 0x7FFF), (0x5555, 0x0AAA, 0x00F0)]
X19E_CASES = [(0xE23, 0xA23), (0x123456, 3), (-0x123456, 3), (0x7FFFFF, 1), (-1, 0), (0x400, 0x10),
              (-0x800000, 7), (5, -2)]
C3_CASES = [(0xA23, 0), (0x123456, 0), (-0x123456, 0), (0x7FFFFF, 0), (0xA23, 3), (-0x123456, 3), (0x800000, 1), (1, 7)]
PCOND_CASES = [(0, 0x3001, 0x290), (1, 0x3001, 0x290), (0, 0x10, 0x10), (1, 0x10, 0x10), (0, 0x10, 0x20),
               (1, 0x20, 0x10), (0, 0xFFF0, 0x10), (1, 0x10, 0xFFF0)]


def setf(w, lo, width, v):
    m = ((1 << width) - 1) << lo
    return (w & ~m) | (v << lo)


def agu(fn):
    w = K.seeds()
    for k, (x, i, r) in enumerate(AGU_CASES):
        b = list(AGU)
        b[2] = setf(b[2], 22, 5, fn)
        b[4] = setf(b[4], 17, 15, i & 0x7FFF)
        b[5] = setf(b[5], 0, 1, i >> 15)
        w += K.asm("lda A14, #%#x" % x, "rimm R5, #%#x" % r) + [K.NOP, K.NOP] + b + [K.NOP, K.NOP]
        w += K.out_a(10, k)
    return w


def x19e(op):
    w = K.seeds()
    b = list(X19E)
    b[0] = setf(b[0], 5, 5, op)
    for k, (a, bv) in enumerate(X19E_CASES):
        w += K.asm(*K.load24(14, a), *K.load24(10, bv)) + [K.NOP, K.NOP] + b + [K.NOP, K.NOP]
        w += K.out_s(12, k)
    return w


def c3(code):
    w = K.seeds()
    for k, (a, n) in enumerate(C3_CASES):
        b = list(C3)
        b[0] = setf(b[0], 25, 6, code)
        b[2] = setf(b[2], 6, 4, n)
        w += K.asm(*K.load24(10, a), "rimm R13, #0x5A5A") + [K.NOP, K.NOP] + b + [K.NOP, K.NOP]
        w += K.out_s(10, 2 * k) + K.out_r(13, 2 * k + 1)
    return w


def pcond(fn):
    w = K.seeds()
    h = setf(PCOND, 7, 5, fn)
    for k, (p, r, a) in enumerate(PCOND_CASES):
        w += K.asm("rimm R1, #%#x" % r, "lda A9, #%#x" % a, "%s p3" % ("x18.pset" if p else "x18.pclr"))
        w += [K.NOP, K.NOP, h, K.NOP, K.NOP] + K.out_p(3, k)
    return w


TABLES = {"agu": (agu, 32), "x19e": (x19e, 32), "c3": (c3, 64), "pcond": (pcond, 32)}


def main(out):
    os.makedirs(out, exist_ok=True)
    for name, (f, n) in TABLES.items():
        for v in range(n):
            K.write(out, "%s_%02d" % (name, v), f(v))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "out"))
