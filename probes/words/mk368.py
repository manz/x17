"""Three-hundred-and-sixty-eighth round: is 82cd2ff2 b2d03002's p9 a counter test on e6.

Kit 362: 82cd2ff2 b2d03002 set p9 and stepped e6 down on positive e6 seeds (0x1060, 0x8C0).
Silicon's packet 0 enters it with e6 = 1 and leaves p9 = 0, as p9 <- (e6 - 1 > 0) would.  census
_a frame (73 slots, mark last), zero seeds but e6 = V, p all P.
  v_V_P     e6 = V (0, 1, 2, 0x7FFF, 0x8000, 0xFFFF), p all P.
Read 292 bytes.  Wipe first.

    python3 -I mk368.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
from mk330 import zero_seeds  # noqa: E402

WORD = [0x82CD2FF2, 0xB2D03002]
VALUES = (0, 1, 2, 0x7FFF, 0x8000, 0xFFFF)


def kit(v, p):
    w = zero_seeds() + K.asm("lde e6, #%#x" % v, *K.p_all(p)) + [K.NOP] + WORD + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for v in VALUES:
            for p in (0, 1):
                i += 1
                name = "v_%x_%d" % (v, p)
                K.write(out, name, kit(v, p))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out368"))
