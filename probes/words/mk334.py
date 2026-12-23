"""Three-hundred-and-thirty-fourth round: which register 18000019 00045000 ..'s p8 reads.

Kit 333: with every seed 0 but e3 / Y:[e3], 18000019 00045000 00000008 27a00000 clears
p8 whatever e3 and Y:[e3] are; kit 330: on gen.py seeds (all nonzero) it sets p8.  p all 0
first in every file.
  all       gen.py seeds.
  no_F      gen.py seeds, family F (s, e, A, R) zeroed.
  one_RK    every seed 0 but register RK (s / e / A / R 1 .. 15) at its gen.py value.
Out p8 (slot 0).  Read 4 bytes.

    python3 -I mk334.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W1800001900045000 = [0x18000019, 0x00045000, 0x00000008, 0x27A00000]
FAMILY = {"s": ("ldi s%d", lambda k: 0x100 * k + 0x23), "e": ("lde e%d", lambda k: 0x1000 + 0x10 * k),
          "A": ("lda A%d", lambda k: 0x200 + 0x10 * k), "R": ("rimm R%d", lambda k: 0x3000 + k)}


def seed_lines(keep):
    lines = []
    for f, (op, val) in FAMILY.items():
        for k in range(1, 16):
            lines.append("%s, #%#x" % (op % k, val(k) if keep(f, k) else 0))
    return lines


def kit(keep):
    w = K.asm(*seed_lines(keep)) + K.asm(*K.p_all(0)) + [K.NOP] + W1800001900045000 + [K.NOP] * 3
    return w + K.out_p(8, 0) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("all", lambda f, k: True)]
    files += [("no_%s" % g, lambda f, k, g=g: f != g) for g in FAMILY]
    files += [("one_%s%d" % (g, j), lambda f, k, g=g, j=j: f == g and k == j) for g in FAMILY for j in range(1, 16)]
    with open(os.path.join(out, "INDEX"), "w") as fh:
        for i, (name, keep) in enumerate(files, 1):
            K.write(out, name, kit(keep))
            fh.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out334"))
