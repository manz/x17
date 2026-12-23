"""What later rounds use of kit 187: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)

import kitlib as K  # noqa: E402
from mk177 import readout  # noqa: E402

W_0000000300300120 = [0x00000003, 0x00300120, 0x78012000, 0x9A000000, 0x00004831, 0x30324000]
W_0000F80001800018 = [0x0000F800, 0x01800018, 0x00000000, 0x00000003, 0x40100060, 0x00000010, 0x0000700C]
W_0C054E1718069200 = [0x0C054E17, 0x18069200, 0x80540300]
W_190281E300180118 = [0x190281E3, 0x00180118, 0x18012000, 0x21800000, 0x00004832, 0x30324000]
W_990281E3A0000119 = [0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000]
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)


def p_lines(p, ps):
    return [*K.p_all(p), *["x18.pset p%d" % k for k in ps]]


def full(word, p, ps, sled=12):
    return K.seeds() + K.asm(*p_lines(p, ps)) + [K.NOP, K.NOP] + word + [K.NOP] * sled + readout()
