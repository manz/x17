"""What later rounds use of kit 544: seeds, frames and readouts.  No kit of its own."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)

import kitlib as K  # noqa: E402

ZERO = {"s": "ldi s%d, #0", "e": "lde e%d, #0", "R": "rimm R%d, #0", "A": "lda A%d, #0"}


def zero(groups):
    return K.asm(*[ZERO[g] % k for g in groups for k in range(1, 16)]) + [K.NOP] * 2
