"""Five-hundred-and-forty-fifth round: which predicate 9c85d7b5 20838c00 / 9c85d7d5 20839400's s4 inverts.

Kit 542: 9c85d7b5 20838c00 and 9c85d7d5 20839400 write s4 <- 1 with p all 0 and 0 with p all 1.
1334 / 1352 took their siblings' s5 (9ca5d6f5 20a38c00, 9ca5d6d5 20a39400) for a constant 1.
Kit 463's frame A and dump, p all 0 but for one:
  <w>_p<k>: w 1fea, 1fee, k 1 .. 15 (only p<k> set).
  1f66_<p>, 1f57_<p>: the two s5 siblings, p all 0 / 1.
  1f66_p<k>, 1f57_p<k>: k 3, 5.
Read 292 bytes.  Wipe first.

    python3 -I mk545.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402

S4 = [("9c85d7b520838c00", [0x9C85D7B5, 0x20838C00]), ("9c85d7d520839400", [0x9C85D7D5, 0x20839400])]
S5 = [("1f66", [0x9CA5D6F5, 0x20A38C00]), ("1f57", [0x9CA5D6D5, 0x20A39400])]


def only(k, w):
    return mk463.kit(K.asm("x18.pset p%d" % k) + [K.NOP] + w, False, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_p%d" % (n, k), only(k, w)) for n, w in S4 for k in range(1, 16)]
    for n, w in S5:
        rows += [("%s_%d" % (n, p), mk463.kit(w, False, p)) for p in (0, 1)]
        rows += [("%s_p%d" % (n, k), only(k, w)) for k in (3, 5)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out545"))
