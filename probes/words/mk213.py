"""Two-hundred-and-thirteenth round: why 026003f7 4283ca00 8c0a0ac0 hangs.

Kit 212: in the ladder frame it fell through, in the 69-slot frame it timed out (p prog and all
0).  The ladder sets s3 / s4 / s9 / s12 0 and s14 1 before the word; the readout frame leaves
the seeds (s_k 0x100k + 0x23, e_k 0x1000 + 0x10k, R_k 0x3000 + k).  Each file: the 69-slot
readout, p prog (p0..p4, p6, p8, p10, p12..p14), with the overrides below.  Read 276 bytes.
  ladpre   s3 / s4 / s9 / s12 0, s14 1 (the ladder's)
  s_zero   s1 .. s15 0
  er_zero  e1 .. e15 and R1 .. R15 0
  s3_0     s3 0
  s4_0     s4 0
  s9_0     s9 0
  s12_0    s12 0
  s14_1    s14 1

    python3 -I mk213.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk184 import full  # noqa: E402
from mk212 import PROG_P, W026003F74283CA00  # noqa: E402

LADPRE = ("ldi s3, #0", "ldi s4, #0", "ldi s9, #0", "ldi s12, #0", "ldi s14, #1")


def main(out):
    os.makedirs(out, exist_ok=True)
    s_zero = tuple("ldi s%d, #0" % k for k in range(1, 16))
    er_zero = tuple("lde e%d, #0" % k for k in range(1, 16)) + tuple("rimm R%d, #0" % k for k in range(1, 16))
    files = (
        ("ladpre", LADPRE), ("s_zero", s_zero), ("er_zero", er_zero),
        ("s3_0", ("ldi s3, #0",)), ("s4_0", ("ldi s4, #0",)), ("s9_0", ("ldi s9, #0",)),
        ("s12_0", ("ldi s12, #0",)), ("s14_1", ("ldi s14, #1",)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, over) in enumerate(files, 1):
            K.write(out, name, full(W026003F74283CA00, 0, PROG_P, over))
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out213"))
