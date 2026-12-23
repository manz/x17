"""Hundred-and-sixty-eighth round: where the x04 at 189dd004 0002a504 .. gets e8 (1394).

189dd004 0002a504 0000006a 00180000 00000000 41000000: mk167 left e8 = 0x43BD from seeds e8 0x1080
and 0x13BC alike (R3 0x3003 -> 0x1CC9); the program goes e8 0x13BC -> 0x13BA.  0x43BD = R3 before
(0x3003) + 0x13BA, and the program's R3 there is 0: e8 <- R3 + 0x13BA?  Or a Y read (x17 reads Y:[8]).
Each file: seeds, p all 0, Y:[8] = Y8 (an st.wr of s11), then R3 = R; the bundle; twelve nops;
slots 0..2 = e8, R3, e1 (e1 first).  Read 12 bytes.
  r3003_y0    R 0x3003, Y8 0
  r0_y0       R 0,      Y8 0
  r100_y0     R 0x100,  Y8 0
  r3003_y55   R 0x3003, Y8 0x55

    python3 -I mk168.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W189DD0040002A504 = [0x189DD004, 0x0002A504, 0x0000006A, 0x00180000, 0x00000000, 0x41000000]
CASES = (("r3003_y0", 0x3003, 0), ("r0_y0", 0, 0), ("r100_y0", 0x100, 0), ("r3003_y55", 0x3003, 0x55))


def copy_e(k, d):
    """s_d <- e_k (mk99's)."""
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(r3, y8):
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s11, #%#x" % y8) + [K.NOP] + K.store(11, 8) + [K.NOP]
    w += K.asm("rimm R3, #%#x" % r3) + [K.NOP, K.NOP] + W189DD0040002A504 + [K.NOP] * 12
    w += copy_e(1, 9) + K.out_s(9, 2)  # e1 first: every out_s reloads it
    return w + K.out_e(8, 0) + K.out_r(3, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, r3, y8) in enumerate(CASES, 1):
            K.write(out, name, kit(r3, y8))
            f.write("%d %s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out168"))
