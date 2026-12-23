"""Three-hundredth round: who stores the pass count at Y:0x2EC4?

The pass test (1469 - 1473): 005001c3 00480008 .. e1 <- Y[0x2EC4], 42e40227 e1 + 1 -> R11, 18c5daf7 c00e0000 .. A12 / s6 <- R11,
00c5d899 02142000 .. p4 <- A12 > 1 (e1 <- 0x2EC4, s6 <- old e1), 1c000015 26c383a0 p3 <- !p4.  Silicon's pass 2 needs
Y:0x2EC4 1, so the count is stored there.  Kit 240's readback frame: Y:0x2EC4 planted 0x1234,
the words from kit 294's state with R11 5, e1 4, s6 7, then 0xB23 reads Y:0x2EC4 back (e3 / s11).
Read 276 bytes.
  r75_79     00c5d899 02142000 .., 1c000015 26c383a0
  r79        1c000015 26c383a0 alone, e1 0x2EC4
  r75        00c5d899 02142000 .. alone
  r72_7a     18c5daf7 c00e0000 .. .. 0xB7A
  ctrl       no words

    python3 -I mk300.py [OUTDIR]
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
from mk220 import E11_E12  # noqa: E402
from mk236 import W40002629  # noqa: E402
from mk285 import PP  # noqa: E402
from mk294 import ST, W72, W75, W79  # noqa: E402

OUT = 0x1C0
ADDR = 0x2EC4
MORE = ("rimm R11, #5", "lde e1, #4", "ldi s6, #7")


def frame(words, over=()):
    w = K.seeds() + K.asm("ldi s11, #0x1234") + [K.NOP] + K.store(11, ADDR) + [K.NOP]
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + list(ST + MORE + tuple(over)) + [*mk180.p_lines(0, PP)]
    w += K.asm(*pre) + [K.NOP, K.NOP] + list(words) + [K.NOP, K.NOP]
    w += K.asm("lde e1, #%d" % ADDR) + [K.NOP] + W40002629 + [K.NOP, E11_E12]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT, hex(len(w))
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("r75_79", frame(W75 + W79)),
        ("r79", frame(W79, ("lde e1, #0x2ec4",))),
        ("r75", frame(W75)),
        ("r72_7a", frame(W72 + W75 + W79)),
        ("ctrl", frame([])),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out300"))
