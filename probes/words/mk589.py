"""Five-hundred-and-eighty-ninth round: what 00004002 00000000 .. compares for p1.

p1 is 1 in both seed frames (kit 586); on packet 3's route it must be 0 (ck145 at 18002017 a0020592 ..).
  z_<g>: group g zero (s, e, R, A, all four).
  s_<b>, e_<b>, r_<b>, a_<b>: register k of the group zero where bit b of k is set: the rows whose p1
  is 0 spell the register.
Frame A, kit 587's readout.  Read 292 bytes.  Wipe first.

    python3 -I mk589.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk544  # noqa: E402
from mk587 import NOP2, SEED, SHOW, WORDS  # noqa: E402

W = dict(WORDS)


def frame(pre):
    return mk463.kit(SEED + pre + W["0000400200000000"] + SHOW, False, 0)


def rows():
    out = [("z_%s" % n, frame(mk544.zero(g))) for n, g in (("s", "s"), ("e", "e"), ("R", "R"), ("A", "A"), ("all", "seRA"))]
    return out + [("%s_%d" % (g.lower(), b), frame(K.asm(*[mk544.ZERO[g] % k for k in range(1, 16) if k >> b & 1]) + NOP2))
                  for g in "seRA" for b in range(4)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w) in enumerate(rows(), 1):
            K.write(out, name, w)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out589"))
