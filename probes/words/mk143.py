"""Hundred-and-forty-third round: which A 1365's p1 compares R2 with.

Kit 142: p1 <- (R2 >= something) at 16 bits, where the something is 0 in the decoder's A but not
with seeded A.  Field guess: A<{S1[2:0], h[31]}> = A5, the A this word writes (read first).
Kit 142's frame (00200017 50010003 .. nopped), R2 = 0x100, then one A changed (the others as the decoder had them:
A5, A2, A3, A6 = 0); slot 0 = p1.  Read 4 bytes.
  a5_ff, a5_101   A5 = 0xFF / 0x101   (1 / 0 if A5)
  a2_101, a3_101, a6_101

    python3 -I mk143.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk142", os.path.join(HERE, "mk142.py"))
M142 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M142)
M140 = M142.M140
CASES = (("a5_ff", 5, 0xFF), ("a5_101", 5, 0x101), ("a2_101", 2, 0x101), ("a3_101", 3, 0x101), ("a6_101", 6, 0x101))


def kit(k, v):
    saved = dict(M140.A)
    try:
        M140.A[k] = v
        return M142.kit(0x100)
    finally:
        M140.A = saved


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, k, v) in enumerate(CASES, 1):
            K.write(out, name, kit(k, v))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out143"))
