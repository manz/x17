"""Two-hundred-and-sixty-second round: 1d0330e3 00000018 ..'s s6 in sequence.

Kit 261: 1c007ff6 10870606 .., 00000122 00000108 .., 10c00137 9006a800 .., 1d0330e3 00000018 .. laid out in program state end with s6 = s7 = 0x5175 (s7 =
X[0x480] through 00000122 00000108 ..), while 1d0330e3 00000018 .. alone gave s6 0 (kits 258, 259; s6 0x623, s7 0x723).  In
sequence 10c00137 9006a800 .. leaves s6 = e3 + R6 = 0x1F + 0xFFE4.  Kit 216's frame, p prog (p4 set).
Read 276 bytes.
  s7_5175     1d0330e3 00000018 .. alone; s7 0x5175
  s6_10003    1d0330e3 00000018 .. alone; s6 0x10003
  s6_3        1d0330e3 00000018 .. alone; s6 3
  both        1d0330e3 00000018 .. alone; s6 0x10003, s7 0x5175
  pair        10c00137 9006a800 .., 1d0330e3 00000018 ..; e3 0x1F, R6 0xFFE4, s7 0x5175
  pair_p0     the same, p all clear

    python3 -I mk262.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk216 import frame  # noqa: E402
from mk256 import W10C001379006A800  # noqa: E402
from mk258 import W1D0330E300000018  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    pair = ("lde e3, #0x1f", "rimm R6, #0xffe4", "ldi s7, #0x5175")
    files = (
        ("s7_5175", frame(W1D0330E300000018, over=("ldi s7, #0x5175",))),
        ("s6_10003", frame(W1D0330E300000018, over=tuple(K.load24(6, 0x10003)))),
        ("s6_3", frame(W1D0330E300000018, over=("ldi s6, #3",))),
        ("both", frame(W1D0330E300000018, over=tuple(K.load24(6, 0x10003)) + ("ldi s7, #0x5175",))),
        ("pair", frame(W10C001379006A800 + W1D0330E300000018, over=pair)),
        ("pair_p0", frame(W10C001379006A800 + W1D0330E300000018, ps=(), over=pair)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out262"))
