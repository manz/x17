"""Four-hundred-and-eighteenth round: the jump predicates of 00200016 04005000 .., cf0181d0 801002c5 and 00200016 03005000 ...

Kit 417: each jumps with p all 1 and not with p all 0.  kit 412's p bisect, gen.py seeds,
census.py's _a frame:
  pb_QQQQ_B   p_k = bit B of k (k = 1 .. 15, B = 0 .. 3)
Read 292 bytes.  Wipe first.

    python3 -I mk418.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk412  # noqa: E402
import mk417  # noqa: E402

JUMPS = (0x0020001604005000, 0xCF0181D0801002C5, 0x0020001603005000)


def main(out):
    os.makedirs(out, exist_ok=True)
    w = dict(mk417.WORDS)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q in JUMPS:
            for b in range(4):
                i += 1
                name = "pb_%04x_%d" % (q, b)
                K.write(out, name, mk412.pb(w[q], b))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out418"))
