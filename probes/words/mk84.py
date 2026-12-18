"""Eighty-fourth round: an AAC x02 that sets p1 on silicon.

0x823 01764c02 00000118 00002000 01800000 00001028 e0020000 (x02; x17: s5 <- e3-ish, no p write).
Silicon, in a decoder, enters with R2 = R12 = 0 and p1 = 0 and leaves p1 = 1; x17 enters with R2 =
R12 = 4.  p all 0, then R2 / R12 as named; slots 0..3 = p1, s5, R2, R12 (16 bytes).
  w823_r0 (R2 = R12 = 0), w823_r4 (4 / 4), w823_r2_0 (R2 0, R12 4), w823_r12_0 (R2 4, R12 0)

    python3 -I mk84.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0x01764C02, 0x00000118, 0x00002000, 0x01800000, 0x00001028, 0xE0020000]


def kit(r2, r12):
    w = K.seeds() + K.asm(*K.p_all(0)) + K.asm("rimm R2, #%d" % r2, "rimm R12, #%d" % r12) + [K.NOP, K.NOP]
    w += W + [K.NOP, K.NOP, K.NOP]
    return w + K.out_p(1, 0) + K.out_s(5, 1) + K.out_r(2, 2) + K.out_r(12, 3)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("w823_r0", 0, 0), ("w823_r4", 4, 4), ("w823_r2_0", 0, 4), ("w823_r12_0", 4, 0)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, r2, r12) in enumerate(files, 1):
            K.write(out, name, kit(r2, r12))
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out84"))
