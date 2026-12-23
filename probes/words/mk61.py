"""What later rounds use of kit 61: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))

import kitlib as K  # noqa: E402

WE = [0x04040230, 0x48173000]
WB = [0x04040230, 0x50177000]
WD = [0x20003017, 0x600105D1, 0x61FE7800]
WC = [0x20004017, 0x28002500, 0x00001400]
WA = [0x28200017, 0x60012D50, 0x61FCB804]
LIVE = {7, 10, 12, 13}


def zeros():
    lines = []
    for k in range(1, 16):
        lines += ["ldi s%d, #0" % k, "lde e%d, #0" % k, "lda A%d, #0" % k, "rimm R%d, #0" % k]
    return K.asm(*lines)


def readout():
    w = K.out_s(1, 0) + K.out_s(3, 1) + K.out_s(5, 2) + K.out_r(4, 3) + K.out_r(5, 4) + K.out_r(8, 5) + K.out_r(10, 6)
    return w + [0x2D25D9CF, 0x20000004 | 1 << 5, K.NOP] + K.out_s(9, 7)  # s9 <- e1
