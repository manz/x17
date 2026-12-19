"""Hundred-and-thirty-ninth round: 1365's p write.

1020: aba00017 0310a812 26000104 left p<S1[7:4]> = p1 = 0 in its frames (cond 13 on R2 = -1 / 5 /
0); 1365: it writes s2 <- s3 << s1.  In a longer program (R2 = 0, s2 <- 0x20) it set p1 = 1.
Kit 137's dec frame (p1 = 0 there) with one change each; slots 0..3 = p1..p4.  Read 16 bytes.
  dec        s3 1, s1 5      (result 0x20)
  zero       s1 0x123        (result 0)
  carry      s3 0x800000, s1 1   (result 0, a bit out)
  sign       s3 0x400000, s1 1   (result 0x800000)

    python3 -I mk139.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk137", os.path.join(HERE, "mk137.py"))
M137 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M137)
CASES = (("dec", {}), ("zero", {1: 0x123}), ("carry", {3: 0x800000, 1: 1}), ("sign", {3: 0x400000, 1: 1}))


def copy_p(k):
    return [0x9D82942E, 0x00240006 | k << 24, K.NOP]


def kit(var):
    w = M137.kit(var)
    w = w[:len(w) - len(K.out_s(2, 0))]
    for k in range(1, 5):
        w += copy_p(k) + K.out_s(12, k - 1)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, var) in enumerate(CASES, 1):
            K.write(out, name, kit(var))
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out139"))
