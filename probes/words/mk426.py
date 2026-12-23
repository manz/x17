"""Four-hundred-and-twenty-sixth round: 08856819 00004502 ..'s p7 against A4's value.

Kit 425: from kit 421's route frame (A4 = 0) 08856819 00004502 .. sets p7; with only A4 = 0x240 it clears it.
08856819 00004502 .. alone, census.py's _a frame:
  r_V        the route frame with A4 = V
  sd_V       gen.py seeds A, p all 0, A4 = V (V = 0 / 0x240)
Read 292 bytes.  Wipe first.

    python3 -I mk426.py [OUTDIR]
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

VALUES = (0, 1, 2, 3, 0x10, 0x240, 0x7FFF, 0x8000, 0xFFFF)


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for v in VALUES:
        rows.append(("r_%x" % v, mk424.frame() + K.asm("lda A4, #%#x" % v) + [K.NOP] + mk422.tail()))
    for v in (0, 0x240):
        rows.append(("sd_%x" % v, C.seeds(False) + K.asm(*K.p_all(0), "lda A4, #%#x" % v) + [K.NOP] + mk422.tail()))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out426"))
