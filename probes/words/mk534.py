"""What later rounds use of kit 534: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)

import kitlib as K  # noqa: E402

S = {2: 0x7FFF00, 5: 0x80, 6: 2, 8: 1, 10: 0xD00}
E = {1: 0x81, 2: 0x400, 3: 0x1A00, 4: 0x3FD, 5: 0x1800, 6: 0x12A6, 10: 0x285A, 11: 0x30, 12: 0x3A0, 14: 0xFFFF}
R = {3: 0x100, 4: 0x880, 5: 1, 7: 0x3A0, 8: 0x400, 9: 0x30, 11: 1, 12: 1, 13: 0x110}
A = {1: 0x1485, 3: 0x31, 4: 0x482, 5: 0xCFF, 6: 0xA7F, 7: 0xF01, 8: 0x1101, 9: 1, 10: 0x440, 11: 2, 12: 0x882,
     15: 7, 16: 2, 17: 0x11C3, 18: 0x11C4}
P_CLEAR = (6, 9, 14)
W02E0001602145560 = [0x02E00016, 0x02145560, 0xEE2DAC65]
W06A000160004000401 = [0x06A00016, 0x00040004, 0x8A000105]
W06A0001600B40034 = [0x06A00016, 0x00B40034, 0x8BFFF105]


def frame():
    w = []
    for i in range(5):
        w += K.asm("ldi s9, #%#x" % (0x70 + i)) + K.store(9, 0x2EC0 + i) + [K.NOP]
    lines = ["rimm R%d, #%#x" % (k, 0) for k in range(1, 16)]
    lines += ["rimm R%d, #%#x" % kv for kv in R.items()]
    lines += ["lda A%d, #%#x" % (k, A.get(k, 0)) for k in range(1, 19) if k != 13]
    lines += ["lde e%d, #%#x" % (k, E.get(k, 0)) for k in range(1, 16)]
    for k in range(1, 16):
        if k != 13:
            lines += K.load24(k, S.get(k, 0))
    lines += ["ldi s13, #0"] + K.p_all(1) + ["x18.pclr p%d" % k for k in P_CLEAR]
    return w + K.asm(*lines) + [K.NOP]
