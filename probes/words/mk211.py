"""Two-hundred-and-eleventh round: 549a096d's ptst p5 (549a096d) against s3.

Kits 209 / 210: the br after it falls through exactly when s3 = s1 (4c2e2107's s3 <- e8 - R1 with
R1 0 gives s3 0x64 = s1); every kit with s3 != s1 took it.  So b looks like s3, not s0, and the
relation is false at equality.  Each file: kit 207's frame (seeds, s overrides, p prog, ptst;
br p5 +0x25; fall-through s12 2, br target s12 3; kit 177's readout: s12 slot 11, p5 slot 58),
s1 0x64.  Read 276 bytes.
  s3_64    s3 0x64
  s3_63    s3 0x63
  s3_65    s3 0x65
  s3_100   s3 0x100
  s3_neg   s3 0xFFFF9C (-0x64)
  s1_neg   s1 0xFFFF9C, s3 0x64

    python3 -I mk211.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk207 import frame  # noqa: E402


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("s3_64", frame({1: 0x64, 3: 0x64})),
        ("s3_63", frame({1: 0x64, 3: 0x63})),
        ("s3_65", frame({1: 0x64, 3: 0x65})),
        ("s3_100", frame({1: 0x64, 3: 0x100})),
        ("s3_neg", frame({1: 0x64, 3: -0x64})),
        ("s1_neg", frame({1: -0x64, 3: 0x64})),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out211"))
