"""Hundred-and-forty-fourth round: which seeded A turns 1365's p1 off?

Kit 142: from kit 140's frame (00200017 50010003 .. nopped, R2 = 0), p1 = 1 with the decoder's A, 0 with every
A1..A15 at its seed (0x200 + 0x10k).  Kit 143: A2 / A3 / A5 / A6 alone at 0x101 do nothing.
Here a group of A left at the seeds (not loaded), the rest as the decoder had them; slot 0 = p1.
Read 4 bytes.
  s1_4, s5_8, s9_12, s13_15   A1..A4 / A5..A8 / A9..A12 / A13..A15 at the seeds

    python3 -I mk144.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk140", os.path.join(HERE, "mk140.py"))
M140 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M140)
GROUPS = (("s1_4", range(1, 5)), ("s5_8", range(5, 9)), ("s9_12", range(9, 13)), ("s13_15", range(13, 16)))


def kit(seeded, r2=0):
    R = dict(M140.R)
    R[2] = r2
    w = K.seeds() + K.asm("ldi s9, #5") + K.store(9, 0x129E) + [K.NOP]
    lines = ["lde e%d, #%#x" % (k, M140.E.get(k, 0)) for k in range(1, 16)] + ["rimm R%d, #%#x" % (k, R.get(k, 0)) for k in range(1, 16)]
    lines += ["lda A%d, #%#x" % (k, M140.A.get(k, 0)) for k in range(1, 16) if k not in seeded]
    lines += K.p_all(0) + ["x18.pset p%d" % k for k in M140.P]
    lines += ["ldi s%d, #%#x" % (k, M140.S.get(k, 0)) for k in range(1, 16) if k != 13] + ["ldi s13, #8"]
    w += K.asm(*lines) + [K.NOP] * 5 + M140.WABA000170310A812 + [K.NOP, K.NOP, K.NOP]
    return w + M140.copy_p(1) + K.out_s(12, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, grp) in enumerate(GROUPS, 1):
            K.write(out, name, kit(set(grp)))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out144"))
