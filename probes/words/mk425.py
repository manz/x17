"""Four-hundred-and-twenty-fifth round: which A register sets 08856819 00004502 ..'s p7.

Kit 424: from kit 421's route frame 08856819 00004502 .. sets p7 unless the A registers come from seed A.  Here
the route frame with one A_k at seed A's 0x200 + 0x10k, 08856819 00004502 .. alone, census.py's _a frame:
  a_K        A_K from seed A, the rest the route frame
Read 292 bytes.  Wipe first.

    python3 -I mk425.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk421 as M  # noqa: E402
import mk422  # noqa: E402
import mk424  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for k in range(1, 16):
        w = mk424.frame() + K.asm("lda A%d, #%#x" % (k, 0x200 + 0x10 * k)) + [K.NOP]
        rows.append(("a_%d" % k, w + mk422.tail()))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out425"))
