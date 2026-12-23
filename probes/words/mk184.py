"""What later rounds use of kit 184: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)

import kitlib as K  # noqa: E402
import mk180  # noqa: E402

FAR = ("lde e3, #0x5000", "lde e4, #0x1234")


def full(word, p, ps, over=()):
    pre = [*over, *mk180.p_lines(p, ps)]
    return K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + word + [K.NOP] * 12 + mk180.readout()
