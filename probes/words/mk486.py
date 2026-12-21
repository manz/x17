"""Four-hundred-and-eighty-sixth round: the whole write set of AAC's two END words.

Kit 475 saw 0x146E / 0x1492 only through the cells stored before their halt (s1, s2); kit 485
and ck89 put e1 near 0x100 entering 0x149B on the route where x17, with no e1 write since 0x1457,
has 0x1600.  Here a not-taken 0x1487 (p7 clear) right after the END cancels its stop (1623) and
the whole dump runs.  0x1487 itself writes s2 <- X:[A5], A5 -= 2.  Kit 463's A / B frames, p all
0, then kit 476's s9 <- e1 copy (s9 = e1 after the words):
  QQQQ_A / QQQQ_B: the END word, 0x1487, copy, dump.
  none_A / none_B: 0x1487 alone, copy, dump (the baseline).
Read 292 bytes.  Wipe first.

    python3 -I mk486.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402
import mk477  # noqa: E402
import mk478  # noqa: E402

W1487 = mk478.WORDS[0][1]
ENDS = [("146e", mk477.ENDS[0][1]), ("1492", mk477.ENDS[1][1]), ("none", [])]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%s" % (t, f), mk463.kit(w + W1487 + [K.NOP] + mk476.E1S9, f == "B", 0)) for t, w in ENDS for f in "AB"]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out486"))
