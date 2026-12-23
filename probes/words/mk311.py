"""Three-hundred-and-eleventh round: kit 310 with A15 2, 3, 5, 6.

Kit 310: after the program's c0000016 00040007 .. to 4c05da66, p3 was set (and 0x443 jumped) for A15 7 only of
0, 1, 4, 7; p7 was clear for A15 1 only.  Alive for p3: A15 == 7, A15 bit 1, A15 & 3 == 3,
A15 > 4 (5, 6); for p7: A15 != 1, A15 & 3 != 1.  x17 has p3 <- A15 >= 2.  Same body and
readout (p3, p6, p7, p10, A15).  Read 20 bytes.
  40 (A15 2)   60 (3)   a0 (5)   c0 (6)

    python3 -I mk311.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk310 import kit  # noqa: E402

STREAMS = (("40", b"\x40"), ("60", b"\x60"), ("a0", b"\xa0"), ("c0", b"\xc0"))


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, b) in enumerate(STREAMS, 1):
            K.write(out, name, kit(False))
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(b * 256)
            f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out311"))
