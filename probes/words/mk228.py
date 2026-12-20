"""Two-hundred-and-twenty-eighth round: the 0x1765 .. 0x1786 run in sequence, program state.

The single-word kits sum to e12 1, R2 5, e3 0x480 at the end of pass 1 (x17 now); silicon's pass 2
starts with e12 3, R2 4, e3 0x484 (0xAA6 / 0x1760 N2).  Here the words run back to back from the
program's pass-1 state: R all 0, Y:0x2869 <- 3, e13 0x11F, e3 0x480, e5 0, e7 0, e12 0, e10 0,
p prog; then e11 <- e12 (40201787); four markers (R1 .. R4 += 1); kit 177's readout.  0x177D is
kit 216's f15 10 copy, which here lands right after its two slots (0x1784, 0x1786).
Read 276 bytes.
  seq_all       0x1765 .. 0x1786 (with 0x177D and its slots)
  seq_176e      0x1765 .. 0x176E
  seq_1777      0x1765 .. 0x1777

    python3 -I mk228.py [OUTDIR]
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
from mk212 import PROG_P, W1770  # noqa: E402
from mk214 import inc  # noqa: E402
from mk215 import WORDS  # noqa: E402
from mk216 import M177D  # noqa: E402
from mk220 import E11_E12, SEQ, Y_TABLE  # noqa: E402

OUT = 0x180
STATE = ("lde e13, #0x11f", "lde e3, #0x480", "lde e5, #0", "lde e7, #0", "lde e12, #0", "lde e10, #0")


def frame(words):
    w = K.seeds() + K.asm("ldi s11, #3") + [K.NOP] + K.store(11, Y_TABLE) + [K.NOP]
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + list(STATE) + [*mk180.p_lines(0, PROG_P)]
    w += K.asm(*pre) + [K.NOP, K.NOP] + words + [E11_E12] + [inc(k) for k in range(1, 5)]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    w = dict(WORDS)
    to_1777 = SEQ + W1770 + w["w1773"] + w["w1777"]
    seq_all = to_1777 + w["w177a"] + w["w177c"] + M177D + w["w1784"] + w["w1786"]
    files = (("seq_all", seq_all), ("seq_176e", SEQ), ("seq_1777", to_1777))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, frame(words))
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out228"))
