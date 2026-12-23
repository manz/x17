"""Two-hundred-and-sixty-seventh round: 00000003 00340108 .. to 1d0330e3 00000018 .. as one piece.

00000122 00000108 .. runs in packet 0 and 10c00137 9006a800 .. never does, yet 00000122 00000108 .. to 1d0330e3 00000018 .. run straight from every state
tried, x17's whole one included (kit 266).  00000003 00340108 .., 00000d40 001c0140 .. and 1c833543 00000140 .. all jump with two slots; if one
is still pending when 1c007ff6 10870606 .. / 00000122 00000108 .. run, control leaves after them.  Kit 237's layout (00000003 00340108 .. ..
0xB23) and state, then 1c007ff6 10870606 .., 00000122 00000108 .., 10c00137 9006a800 .., 1d0330e3 00000018 .. at their offsets, then kit 216's fifteen
markers.  Y:0x2A70 .. 0x2A77 <- 0x1F (the band fill).  Kit 216's frame (OUT 0x180).
Read 276 bytes.
  lay_e9_5    kit 237's state, e9 5 (a short loop)
  lay_prog    kit 237's state (e9 0x3FD)
e1 (0x2A70 after d4054e10 e01c63b0, + 1 per 00000122 00000108 .. run), e8 (9 after 0xB2D, 0x3FF after 1c007ff6 10870606 ..) and A8 / e5 say
how far it got; markers not at 1 (R1 / R2: 1d0330e3 00000018 ..'s e5 add + 1) or a timeout name a jump.

    python3 -I mk267.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk216  # noqa: E402
from mk216 import frame  # noqa: E402
from mk218 import P_0000000300340108  # noqa: E402
from mk237 import LAYOUT, STATE  # noqa: E402
from mk251 import W0000012200000108  # noqa: E402
from mk256 import W10C001379006A800  # noqa: E402
from mk258 import W1C007FF610870606, W1D0330E300000018  # noqa: E402

WORDS = LAYOUT + W1C007FF610870606 + W0000012200000108 + W10C001379006A800 + W1D0330E300000018


def run(over):
    plant = []
    for a in range(0x2A70, 0x2A78):
        plant += K.asm("ldi s11, #0x1f") + [K.NOP] + K.store(11, a) + [K.NOP]
    seeds = K.seeds
    K.seeds, mk216.OUT = (lambda: plant + seeds()), 0x180
    try:
        return frame(WORDS, ps=P_0000000300340108, over=over)
    finally:
        K.seeds, mk216.OUT = seeds, 0x100


def main(out):
    os.makedirs(out, exist_ok=True)
    assert len(WORDS) == 40
    files = (("lay_e9_5", run(STATE + ("lde e9, #5",))), ("lay_prog", run(STATE)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out267"))
