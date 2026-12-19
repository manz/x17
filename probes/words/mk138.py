"""Hundred-and-thirty-eighth round: what in kit 137's frame makes 1020's word write s2 = 0x20?

Kit 137: from the decoder's registers and p, aba00017 0310a812 26000104 wrote s2 = 0x20 whatever
s10 / s13 held; from seeds, 0.  Candidate s3 << s1 (1 << 5).  Same frame as kit 137's dec with one
change each; slot 0 = s2.  Read 4 bytes.
  s1_4, s1_5, s1_6   s1 = 4 / 5 / 6, s3 = 1      (0x10 / 0x20 / 0x40)
  s3_3               s3 = 3, s1 = 5              (0x60)
  p0                 as dec with p all 0
  s7s8_0             s7 = s8 = 0

    python3 -I mk138.py [OUTDIR]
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

CASES = (("s1_4", {1: 4}, True), ("s1_5", {1: 5}, True), ("s1_6", {1: 6}, True), ("s3_3", {3: 3}, True),
         ("p0", {}, False), ("s7s8_0", {7: 0, 8: 0}, True))


def kit(var, with_p):
    if not with_p:
        saved, M137.P = M137.P, ()
        try:
            return M137.kit(var)
        finally:
            M137.P = saved
    return M137.kit(var)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, var, p) in enumerate(CASES, 1):
            K.write(out, name, kit(var, p))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out138"))
