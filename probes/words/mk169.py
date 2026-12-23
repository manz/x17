"""Hundred-and-sixty-ninth round: the x17 word 04d48017 120b00c0 400001b4 x17 traps on (04d48017 120b00c0 ..).

x17 has no decode for it (S2 class 010).  Each file: seeds (s_k = 0x100k + 0x23, e_k = 0x1000 + 0x10k,
A_k = 0x200 + 0x10k, R_k = 0x3000 + k), p all P; the word; twelve nops (it may jump or stop); then
  slot 0        e1 (through s9: s9 is not read; s13 / s14 are out_s's scratch)
  1..12         s1..s8, s10, s11, s12, s15
  13..27        R1..R15
  28..42        A1..A15
  43..52        e2..e11
  53..68        p0..p15
Read 276 bytes (69 slots).
  p0, p1    p all 0 / all 1

    python3 -I mk169.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x04D48017, 0x120B00C0, 0x400001B4]
S_READ = (1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 15)


def copy_e(k, d):
    """s_d <- e_k (mk99's)."""
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def readout():
    # e1 first (every out_s reloads it); s before R / A / e / p, whose copies use s9 / s10 / s12;
    # R before A (out_a goes through R6); p last (out_p writes A13).
    w = copy_e(1, 9) + K.out_s(9, 0)
    slot = 1
    for k in S_READ:
        w += K.out_s(k, slot)
        slot += 1
    for k in range(1, 16):
        w += K.out_r(k, slot)
        slot += 1
    for k in range(1, 16):
        w += K.out_a(k, slot)
        slot += 1
    for k in range(2, 12):
        w += K.out_e(k, slot)
        slot += 1
    for k in range(16):
        w += K.out_p(k, slot)
        slot += 1
    assert slot == 69
    return w


def kit(p):
    return K.seeds() + K.asm(*K.p_all(p)) + [K.NOP, K.NOP] + WORD + [K.NOP] * 12 + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, p in enumerate((0, 1), 1):
            K.write(out, "p%d" % p, kit(p))
            f.write("%d p%d one 276\n" % (i, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out169"))
