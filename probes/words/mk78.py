"""Seventy-eighth round: is a bcc-headed ystm's R load predicated on p1?

d0142650 4216010a (an AAC decoder's 0x1F6E; x17: e3 <- 0x10AD, R1 <- Y:[e2], p1 <- 0).  Silicon,
entering with p1 = 0, loads nothing into R1.  Y:[e2 = 0x7E0] = 0x2, e3 = 0x2A6C, R1 = 0x99.
Slots 0 / 1 / 2 / 3 = R1, e3, p1, p2 (16 bytes).
  w1f6e_p0 (p all 0), w1f6e_p1 (p1 = 1, rest 0), w1f6e_pall (p all 1)

    python3 -I mk78.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0xD0142650, 0x4216010A]


def kit(ps):
    w = K.seeds() + K.asm("ldi s9, #2") + K.store(9, 0x7E0)
    w += K.asm("lde e2, #0x7e0", "lde e3, #0x2a6c", "rimm R1, #0x99") + K.asm(*K.p_all(0))
    w += K.asm(*["x18.pset p%d" % k for k in ps]) + [K.NOP, K.NOP] + W + [K.NOP, K.NOP, K.NOP]
    return w + K.out_r(1, 0) + K.out_e(3, 1) + K.out_p(1, 2) + K.out_p(2, 3)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("w1f6e_p0", []), ("w1f6e_p1", [1]), ("w1f6e_pall", list(range(1, 16)))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ps) in enumerate(files, 1):
            K.write(out, name, kit(ps))
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out78"))
