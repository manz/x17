"""Four-hundred-and-twenty-seventh round: 08856819 00004502 ..'s p7 against A4's value.

Kit 426: 08856819 00004502 .. sets p7 for sx16(A4) <= 3, clears it for 0x10 .. 0x7FFF.  Here A4 = 4 .. 0xF.
08856819 00004502 .. alone, census.py's _a frame:
  r_V        the route frame with A4 = V
Read 292 bytes.  Wipe first.

    python3 -I mk427.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk422  # noqa: E402
import mk424  # noqa: E402

VALUES = tuple(range(4, 0x10))


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for v in VALUES:
        rows.append(("r_%x" % v, mk424.frame() + K.asm("lda A4, #%#x" % v) + [K.NOP] + mk422.tail()))
    for v in ():
        rows.append(("sd_%x" % v, C.seeds(False) + K.asm(*K.p_all(0), "lda A4, #%#x" % v) + [K.NOP] + mk422.tail()))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out427"))
