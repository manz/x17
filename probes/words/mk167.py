"""Hundred-and-sixty-seventh round: the e8 and e3 writes in 189dd004 0002a504 ....00000017 36030080 ..'s run-through (1394, 1395).

program, silicon vs x17 at 607397c: across 189dd004 0002a504 0000006a 00180000 00000000
41000000 silicon has e8 0x13BC -> 0x13BA (x17 keeps it); by 00000018 00040180 .. silicon has e3 = e4 = 0x13AA where
x17 keeps e3 0x2EC9, from 0x18D6 80a00010 a80a0000, 00027557 0006a200 80040400 or 00000017 36030080 ..
00000017 36030080 40002c06.
Each file: seeds (e_k = 0x1000 + 0x10k, R_k = 0x3000 + k, s_k = 0x100k + 0x23), p all 0, [e8 = E];
one bundle; twelve nops (in case it jumps); slots 0 = e1, 1..10 = e2..e11, 11..25 = R1..R15,
26..41 = p0..p15.  Read 168 bytes.
  w18d0, w18d0_e8   the x04 at 189dd004 0002a504 .. (seed e8 0x1080 / the program's 0x13BC)
  w18d6, w18d8, w18db

    python3 -I mk167.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W189DD0040002A504 = [0x189DD004, 0x0002A504, 0x0000006A, 0x00180000, 0x00000000, 0x41000000]
W80A00010A80A0000 = [0x80A00010, 0xA80A0000]
W000275570006A200 = [0x00027557, 0x0006A200, 0x80040400]
W0000001736030080 = [0x00000017, 0x36030080, 0x40002C06]
CASES = (("w189dd0040002a504", W189DD0040002A504, None), ("w189dd0040002a504_e8", W189DD0040002A504, 0x13BC), ("w80a00010a80a0000", W80A00010A80A0000, None), ("w000275570006a200", W000275570006A200, None),
         ("w0000001736030080", W0000001736030080, None))


def copy_e(k, d):
    """s_d <- e_k (mk99's)."""
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(word, e8):
    pre = K.p_all(0) + (["lde e8, #%#x" % e8] if e8 is not None else [])
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + word + [K.NOP] * 12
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
        for i, (name, word, e8) in enumerate(CASES, 1):
            K.write(out, name, kit(word, e8))
            f.write("%d %s one 168\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out167"))
