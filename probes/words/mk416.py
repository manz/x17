"""Four-hundred-and-sixteenth round: which old A12 values clear 00000003 00000000 ..'s p7.

Kit 415: 00000003 00000000 .. sets p7 with A12 = 0 or 0xC00 before it and clears it with A12 = 1, whatever
X:[A12] or R12 hold.  This sweeps A12 (kit 415's frame, X:[A] = 0, R12 = 0, p all 0):
  a_A   A12 <- A before 00000003 00000000 ..
Read 292 bytes.  Wipe first.

    python3 -I mk416.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk415  # noqa: E402

AS = (1, 2, 3, 4, 5, 7, 8, 0x11, 0x101, 0xC01, 0x880, 0x881, 0x7FFF, 0x8000, 0x8001, 0xFFFE, 0xFFFF)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, a in enumerate(AS, 1):
            name = "a_%x" % a
            K.write(out, name, mk415.kit(a, 0, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out416"))
