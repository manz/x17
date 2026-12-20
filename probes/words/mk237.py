"""Two-hundred-and-thirty-seventh round: 0xB0E .. 0xB23 laid out as in the program.

Kit 236: 0xB21 is e1 <- #0x2A70 and 0xB23 is e3 <- Y[e1], so 0xB1B's "e1 - 1, loop on p4" can't
end on e1 with them as its slots (kit 226 never ended).  In the program 0xB1B is also 0xB0E's
second slot and 0xB14's first, and 0xB0E / 0xB14 / 0xB1B all jump to 0xB1B.  Here the five words
sit at their program offsets (0xB0E, 0xB14, 0xB1B, 0xB21, 0xB23), then kit 216's fifteen markers
and readout; x17's state at 0xB0E: e1 1, e2 0x2A70, e3 0x880, e8 0x64, e9 0x3FD, p0, p3..p6, p8,
p10, p12..p14.  The markers' counts show how often the code after 0xB23 runs; a timeout is a loop
that never ends.  Read 276 bytes.
  lay_prog   that state
  lay_e9     e9 5
  lay_p4off  p4 clear (0xB0E falls through)

    python3 -I mk237.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame as frame216  # noqa: E402
from mk218 import P_B0E, WB0E  # noqa: E402
from mk222 import WB14  # noqa: E402
from mk224 import WB1B  # noqa: E402
from mk236 import B21, B23  # noqa: E402

LAYOUT = WB0E + WB14 + WB1B + B21 + B23
STATE = ("lde e1, #1", "lde e2, #0x2a70", "lde e3, #0x880", "lde e8, #0x64", "lde e9, #0x3fd")


def main(out):
    os.makedirs(out, exist_ok=True)
    assert len(LAYOUT) == 0xB24 - 0xB0E
    no_p4 = tuple(k for k in P_B0E if k != 4)
    files = (
        ("lay_prog", frame216(LAYOUT, ps=P_B0E, over=STATE)),
        ("lay_e9", frame216(LAYOUT, ps=P_B0E, over=STATE + ("lde e9, #5",))),
        ("lay_p4off", frame216(LAYOUT, ps=no_p4, over=STATE)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(files, 1):
            K.write(out, name, w)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out237"))
