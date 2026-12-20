"""Two-hundred-and-fortieth round: who fills Y:0x2A70.. with 0x1F.

Silicon at 0xB24 (after 0xB0E .. 0xB23's minimum): s6 = s7 = e3 = 0x1F, so the 1024-line buffer
at 0x2A70 holds 0x1F (at least >= 0x1F everywhere, 0x1F first and last); x17's is 0.  The band
pass sets s3 0x1F (0x1770) and walks e10 = 0x2A70 + the band's lines (0x1770 / 0x177A).  Each
file plants 0x1234 at Y:0x2A70 .. 0x2A75, runs kit 228's 0x1765 .. 0x1786 sequence from the
program's pass-1 state (band 0: lines 0 .. 3), then reads one address back with 0xB23 (lde e1;
e3 / s11 <- Y[e1]) before the copy and readout (OUT 0x180).  Read 276 bytes.
  rb_2a70 rb_2a71 rb_2a73 rb_2a74 rb_2a75

    python3 -I mk240.py [OUTDIR]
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
from mk215 import WORDS  # noqa: E402
from mk216 import M177D  # noqa: E402
from mk220 import E11_E12, SEQ, Y_TABLE  # noqa: E402
from mk228 import STATE  # noqa: E402
from mk236 import B23  # noqa: E402

OUT = 0x1C0
W = dict(WORDS)
SEQ_ALL = (SEQ + W1770 + W["w1773"] + W["w1777"] + W["w177a"] + W["w177c"] + M177D
           + W["w1784"] + W["w1786"])


def frame(addr):
    w = K.seeds() + K.asm("ldi s11, #3") + [K.NOP] + K.store(11, Y_TABLE) + [K.NOP]
    w += K.asm("ldi s11, #0x1234") + [K.NOP]
    for a in range(0x2A70, 0x2A76):
        w += K.store(11, a) + [K.NOP]
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + list(STATE) + [*mk180.p_lines(0, PROG_P)]
    w += K.asm(*pre) + [K.NOP, K.NOP] + SEQ_ALL + [K.NOP, K.NOP]
    w += K.asm("lde e1, #%d" % addr) + [K.NOP] + B23 + [K.NOP, E11_E12]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT, hex(len(w))
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, a in enumerate((0x2A70, 0x2A71, 0x2A73, 0x2A74, 0x2A75), 1):
            K.write(out, "rb_%x" % a, frame(a))
            f.write("%d rb_%x one 276\n" % (i, a))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out240"))
