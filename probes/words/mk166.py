"""Hundred-and-sixty-sixth round: the p1 write of the x12 AGU 23a00032 22780000 (1393).

In the program at 23a00032 22780000 silicon cleared p1 (1 -> 0) where x17 keeps it, so 00000003 00680000 .. (1322)
fell through.  x17 runs it as the x12 AGU: R<S[24:21]> = R3 <- fn 0 of (e<h[8:5]> = e1, R0).  Its
S[20:19] = 11 is 1115's mode (236c8672 26180100 cleared p3), so p1 may be a test of the result.
Each file: seeds (e_k = 0x1000 + 0x10k, R_k = 0x3000 + k), then e1 = E and p as below; the word;
three nops; slots 0 = e1, 1..10 = e2..e11, 11..25 = R1..R15, 26..41 = p0..p15.  Read 168 bytes.
  all1_e1     p all 1, E 0x1010
  p1_e1       p1 only, E 0x1010
  all0_e1     p all 0, E 0x1010
  p1_e0       p1 only, E 0
  p1_eneg     p1 only, E 0x8000

    python3 -I mk166.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x23A00032, 0x22780000]
ALL = tuple(range(1, 16))
CASES = (("all1_e1", ALL, 0x1010), ("p1_e1", (1,), 0x1010), ("all0_e1", (), 0x1010), ("p1_e0", (1,), 0),
         ("p1_eneg", (1,), 0x8000))


def copy_e(k, d):
    """s_d <- e_k (mk99's)."""
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(ps, e1):
    pre = K.p_all(0) + ["x18.pset p%d" % k for k in ps] + ["lde e1, #%#x" % e1]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + WORD + [K.NOP, K.NOP, K.NOP]
    w += copy_e(1, 9) + K.out_s(9, 0)  # e1 first: every out_s reloads it
    for k in range(2, 12):
        w += K.out_e(k, k - 1)
    for k in range(1, 16):
        w += K.out_r(k, 10 + k)
    for k in range(16):
        w += K.out_p(k, 26 + k)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ps, e1) in enumerate(CASES, 1):
            K.write(out, name, kit(ps, e1))
            f.write("%d %s one 168\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out166"))
