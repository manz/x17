"""Two-hundred-and-thirty-ninth round: what the 1c833543 00000140 .. loop does with what it reads.

Kit 238: no stores; s7 ends holding Y[0x2E6F] (the walk's last line), s6 0 with Y zero but one
line.  Kits 218 / 222 / 224 saw s6 / s7 values (0x15DF, 0x10AA, 0xFFA60C, 0x4766) over frames whose
Y was not zero: s6 looks like an accumulator.  Here e9 5 (six rounds, e8 0x2A72 .. 0x2A78) over
Y:0x2A70 .. 0x2A79 holding a pattern, kit 237's layout and state otherwise, kit 216's markers and
readout.  Read 276 bytes.
  pow2     Y:0x2A70 + i = 1 << i
  ramp     Y:0x2A70 + i = 0x10 (i + 1)
  neg      Y:0x2A70 + i = -(i + 1)
  one_mid  Y:0x2A75 = 0x100, the rest 0

    python3 -I mk239.py [OUTDIR]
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
from mk237 import LAYOUT, STATE  # noqa: E402

OUT = 0x1C0
BASE = 0x2A70


def frame(values):
    w = K.seeds()
    for i, v in enumerate(values):
        w += K.asm(*K.load24(11, v)) + [K.NOP] + K.store(11, BASE + i) + [K.NOP]
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + list(STATE) + ["lde e9, #5"]
    w += K.asm(*pre, *mk180.p_lines(0, P_0000000300340108)) + [K.NOP, K.NOP] + LAYOUT + [K.NOP, K.NOP]
    w += [inc(k) for k in range(1, 16)]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT, hex(len(w))
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("pow2", [1 << i for i in range(10)]),
        ("ramp", [0x10 * (i + 1) for i in range(10)]),
        ("neg", [-(i + 1) & 0xFFFF for i in range(10)]),
        ("one_mid", [0x100 if i == 5 else 0 for i in range(10)]),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, vals) in enumerate(files, 1):
            K.write(out, name, frame(vals))
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out239"))
