"""What later rounds use of kit 421: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))

import kitlib as K  # noqa: E402

R = [0, 0, 0, 0x31, 1, 0, 0x3A0, 0x400, 0x30, 0, 0, 0, 0x110, 0, 0]
S = [0, 0x30, 0x33, 4, 3, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]
A = [0x400, 0, 0x31, 0, 0x3A0, 0x13C7, 1, 0x31, 1, 0x31, 2, 0x1346, 0, 0, 7]
E = [0x10A2, 0, 0x2ECA, 0x10A2, 0, 0, 0, 0x1450, 0x10BC, 0x285A, 0x30, 0x3A0, 0x400, 0xFFFF, 0]
W0885681900004502 = [0x08856819, 0x00004502, 0xB801F103, 0x89D20001]
P0 = (6, 7, 9, 14)


def frame(y13ba, p7):
    w = []
    for addr, v in ((0x13BA, y13ba), (0x10A2, 0), (0x10AD, 0)):
        w += K.asm("ldi s2, #%#x" % v) + [K.NOP] + K.store(2, addr) + [K.NOP]
    w += K.asm("lda A1, #0", "ldi s2, #0") + [K.NOP] + K.asm("stx A1, s2") + [K.NOP]
    clear = [k for k in P0 if not (k == 7 and p7)]
    w += K.asm(*K.p_all(1, skip=clear), *["x18.pclr p%d" % k for k in clear])
    lines = []
    for k in range(1, 16):
        if k != 13:
            lines += K.load24(k, S[k - 1])
        lines += ["lde e%d, #%#x" % (k, E[k - 1]), "rimm R%d, #%#x" % (k, R[k - 1]),
                  "lda A%d, #%#x" % (k, A[k - 1])]
    return w + K.asm(*lines, "ldi s13, #0") + [K.NOP]
