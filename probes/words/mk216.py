"""Two-hundred-and-sixteenth round: kit 215's readings with a second seed, and 000001c0 ccf00318 .. landing clean.

Kit 215 (one seed each): 00000019 00040000 .. R3 0 -> 2 with its marker (R3 + 1, or R3 <- 1?) and p5 <- 1;
1142a817 b20ce19c .. A5 <- 0x210 (A1's seed?) and p5 <- 1; 42ed60e7 R11 <- 0x1071 (e7 0x1070 + 1?).  m177d's
f15 3 landed inside its own seven syllables (q + 3), so the bundle decoded from there swallowed
markers +1 .. +3: its s6 / s12 / R1 / p2 readings may be that stray bundle's.  Marker +k sits
at q + 6 + k; +1 / +2 are the slots, so f15 10 lands on +4's head and skips +3 cleanly.  Same
frame as kit 215.  Read 276 bytes.
  w1773_r3      00000019 00040000 .., R3 5 (other R 0)
  w1777_a1      1142a817 b20ce19c .., A1 0x300
  w1786_e7      42ed60e7, e7 0x20
  m177d_10      000001c0 ccf00318 .., f15 10, p prog
  m177d_10_p0   000001c0 ccf00318 .., f15 10, p all 0
  m177d_10_e3   000001c0 ccf00318 .., f15 10, p prog, e3 0x2000, s6 0x55, s12 0x66

    python3 -I mk216.py [OUTDIR]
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
from mk212 import PROG_P  # noqa: E402
from mk214 import OUT, inc  # noqa: E402

W0000001900040000 = [0x00000019, 0x00040000, 0xAE010EE3, 0x15201980]
W1142A817B20CE19C = [0x1142A817, 0xB20CE19C, 0x40002C00]
W42ED60E7 = [0x42ED60E7]
M000001C0CCF00318 = [0x000001C0, 10 << 18, 0x00008242, 0x20000001, 0x02000060, 0x00200008, 0x00000000]


def frame(word, ps=PROG_P, over=()):
    pre = ["rimm R%d, #0" % k for k in range(1, 16)] + list(over) + [*mk180.p_lines(0, ps)]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + word + [inc(k) for k in range(1, 16)]
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("w0000001900040000_r3", frame(W0000001900040000, over=("rimm R3, #5",))),
        ("w1142a817b20ce19c_a1", frame(W1142A817B20CE19C, over=("lda A1, #0x300",))),
        ("w42ed60e7_e7", frame(W42ED60E7, over=("lde e7, #0x20",))),
        ("m000001c0ccf00318_10", frame(M000001C0CCF00318)),
        ("m000001c0ccf00318_10_p0", frame(M000001C0CCF00318, ps=())),
        ("m000001c0ccf00318_10_e3", frame(M000001C0CCF00318, over=("lde e3, #0x2000", "ldi s6, #0x55", "ldi s12, #0x66"))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out216"))
