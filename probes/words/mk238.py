"""Two-hundred-and-thirty-eighth round: what the 1c833543 00000140 .. loop writes.

Kit 237: 00000003 00340108 .. .. 0xB23 at program offsets ends, e8 walking 0x2A72 .. 0x2A70 + e9 + 3 (one + 1
a round, e9 + 1 rounds), e1 0x2A70 and e3 <- Y[0x2A70] at the end; nothing else moved in the
69 slots.  A loop that long that only walks e8 is likely storing through it (0x2A70 .. 0x2E6F is
the 1024-line buffer e10 / e12 index).  Each file stores 0x1234 at one Y address first, runs kit
237's layout (x17's state at 00000003 00340108 .., e9 0x3FD), then reads that address back with 0xB23 itself
(lde e1, the address; 0xB23: e3 / s11 <- Y[e1]) before kit 216's markers and readout.
Read 276 bytes.
  y_2a75   Y:0x2A75
  y_2c00   Y:0x2C00
  y_2e6f   Y:0x2E6F
  y_2e75   Y:0x2E75 (past the walk)

    python3 -I mk238.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk175 import jmp17  # noqa: E402
from mk177 import readout  # noqa: E402
from mk214 import inc  # noqa: E402
from mk218 import P_0000000300340108  # noqa: E402
from mk236 import W40002629  # noqa: E402
from mk237 import LAYOUT, STATE  # noqa: E402

OUT = 0x180


def frame(addr):
    w = K.seeds() + K.asm("ldi s11, #0x1234") + [K.NOP] + K.store(11, addr) + [K.NOP]
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + list(STATE) + [*mk180.p_lines(0, P_0000000300340108)]
    w += K.asm(*pre) + [K.NOP, K.NOP] + LAYOUT + [K.NOP, K.NOP]
    w += K.asm("lde e1, #%d" % addr) + [K.NOP] + W40002629 + [K.NOP]
    w += [inc(k) for k in range(1, 16)]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, a in enumerate((0x2A75, 0x2C00, 0x2E6F, 0x2E75), 1):
            K.write(out, "y_%x" % a, frame(a))
            f.write("%d y_%x one 276\n" % (i, a))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out238"))
