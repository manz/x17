"""Hundred-and-forty-fifth round: which of A9..A12 1365's p1 reads, and how.

Kit 144: A9..A12 at their seeds (with R2 = 0) turn p1 off; the decoder had A9 = A10 = A11 = 0,
A12 = 0x480.  kit 144's frame; slot 0 = p1.  Read 4 bytes.
  a9, a10, a11, a12          that A alone at its seed (0x290 / 0x2A0 / 0x2B0 / 0x2C0), R2 = 0
  aK_ff, aK_101 (K = 9..11)  R2 = 0x100, that A = 0xFF / 0x101   (1 / 0 for p1 <- R2 >= AK)

    python3 -I mk145.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk144", os.path.join(HERE, "mk144.py"))
M144 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M144)
M140 = M144.M140


def kit(seeded=(), r2=0, a=None):
    saved_r, saved_a = dict(M140.R), dict(M140.A)
    try:
        if a:
            M140.A.update(a)
        w = M144.kit(set(seeded), r2)
    finally:
        M140.R, M140.A = saved_r, saved_a
    return w


CASES = [("a%d" % k, dict(seeded=(k,))) for k in (9, 10, 11, 12)]
for k in (9, 10, 11):
    CASES += [("a%d_ff" % k, dict(r2=0x100, a={k: 0xFF})), ("a%d_101" % k, dict(r2=0x100, a={k: 0x101}))]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, kw) in enumerate(CASES, 1):
            K.write(out, name, kit(**kw))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out145"))
