"""Hundred-and-sixty-third round: where 1315's 003801d6 18a82040 a042a100 gets e2 (1390).

x17 (1315, mk80 / mk81) writes p1 <- NOT p2 and nothing else.  In the program at 003801d6 18a82040 .. silicon
also left e2 = 0x31 = R10 (e2 0 before, R10 0x31, p1 1, p2 1, p4 1).
Each file: seeds (e_k = 0x1000 + 0x10k, R_k = 0x3000 + k), then R10 = 0x5A31, p1..p15 as below; the
word; three nops; slots 0..10 = e1..e11, 11..25 = R1..R15, 26 / 27 = p1 / p2.  Read 112 bytes.
  p_none   p all 0
  p_all    p all 1
  p2       p2 = 1 only
  p1       p1 = 1 only
  p124     p1, p2, p4 = 1 (the program's)

    python3 -I mk163.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x003801D6, 0x18A82040, 0xA042A100]
CASES = (("p_none", ()), ("p_all", tuple(range(1, 16))), ("p2", (2,)), ("p1", (1,)), ("p124", (1, 2, 4)))


def copy_e(k, d):
    """s_d <- e_k (mk99's)."""
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(ps):
    pre = K.p_all(0) + ["x18.pset p%d" % k for k in ps] + ["rimm R10, #0x5a31"]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + WORD + [K.NOP, K.NOP, K.NOP]
    w += copy_e(1, 9) + K.out_s(9, 0)  # e1 first: every out_s reloads it
    for k in range(2, 12):
        w += K.out_e(k, k - 1)
    for k in range(1, 16):
        w += K.out_r(k, 10 + k)
    return w + K.out_p(1, 26) + K.out_p(2, 27)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ps) in enumerate(CASES, 1):
            K.write(out, name, kit(ps))
            f.write("%d %s one 112\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out163"))
