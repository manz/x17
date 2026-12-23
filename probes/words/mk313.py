"""What later rounds use of kit 313: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)

import kitlib as K  # noqa: E402
from mk126 import ENABLE  # noqa: E402
from mk312 import PAT, PROBE  # noqa: E402


def kit(word):
    pre = K.asm(*K.p_all(0), "x18.pset p3")
    return K.seeds() + pre + ENABLE + word + [K.NOP] * 3 + PROBE + [K.NOP, K.NOP] + K.out_a(15, 0)
