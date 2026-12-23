"""What later rounds use of kit 563: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)

import kitlib as K  # noqa: E402
from mk191 import half  # noqa: E402
from mk550 import lda  # noqa: E402

S, E, R, A = ({3: 0x1, 4: 0x4, 5: 0x7e, 6: 0x7e, 8: 0x1, 11: 0x2},
              {2: 0xfffd, 3: 0x2ed1, 4: 0x2a6c, 5: 0x480, 6: 0x12a6, 10: 0x285a, 11: 0x30, 12: 0x3a0, 14: 0xffff},
              {3: 0x1, 5: 0xc00, 6: 0x31, 7: 0x3a0, 8: 0x1451, 9: 0x30, 12: 0x4, 13: 0x110},
              {1: 0x7e, 3: 0x31, 4: 0x1, 5: 0xcff, 6: 0xa7f, 7: 0xf01, 8: 0x1447, 9: 0x1, 10: 0x440, 12: 0x480, 15: 0x1})
P = (3, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15)
Y = {0x10AD: 0, 0x12A6: 1, 0x12A0: 0x31, 0x12A2: 0x32, 0x12A4: 1, 0x129E: 5}
WORDS = [("100031c14e54058a", [0x100031C1, 0x4E54058A, 0x00024280, 0x80000003, 0x00000081, 0x00001800, 0x00000000]), ("1000400400000582", [0x10004004, 0x00000582, 0x00100000, 0x20000000, 0x00000839, 0x32060000]), ("1400000fa0002000", [0x1400000F, 0xA0002000]),
         ("28f6469046860000", [0x28F64690, 0x46860000]),
         ("5ac0028a", [0x5AC0028A]), ("641568104414012a", [0x64156810, 0x4414012A]),
         ("d01568104014010a", [0xD0156810, 0x4014010A])]


def route(p1):
    out = [w for a, v in Y.items() for w in half(a, v)]
    for k in range(1, 16):
        out += K.asm(*K.load24(k, S.get(k, 0)), "lde e%d, #%#x" % (k, E.get(k, 0)), "rimm R%d, #%#x" % (k, R.get(k, 0)))
        if k != 13:
            out += lda(k, A.get(k, 0))
    return out + K.asm(*["x18.pset p%d" % k for k in P + ((1,) if p1 else ())]) + [K.NOP] * 2
