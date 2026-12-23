"""Hundred-and-sixtieth round: the Y stores x17 misses at 0x38C / 0x391, 0x39A and 000001d7 60010009 .. (1385-1387).

packet 0 on silicon (whole-Y halts):
  1385  0x391 38029d16 00158500 ee370075: Y[e1 before] <- s5, then e1 <- #head 0x14E8 (e1 came from
        38029d36 00158700 f2370077's head, 0x14E9).  x17 sets e1, stores nothing.
  1386  c0903c51 20200003 c0903c51 20200003: Y[e1] <- s3.  x17 stores nothing.
  1387  000001d7 60010009 64021a0a (jumps to 150001c3 00280018 ..): Y[e2] <- s3, e2 <- 0.  x17: e2 <- 0 only.
Each file: seeds (s3 0x323, s5 0x523); Y zeroed at the peek cells below (st.wr of s11 = 0); then
lde e1 #0x1010, e2 #0x1020, e9 #0x1090, two nops; the words; twelve nops (1387's jump lands in them);
slots 0..4 = e1, e2, e9, s3, s5.  Read 20 bytes, then peek Y at 0, 0x1010, 0x1020, 0x1090, 0x14E8,
0x14E9.
  w38c, w391, w38c_391, w39a, w1f8c

    python3 -I mk160.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W38C = [0x38029D36, 0x00158700, 0xF2370077]
W391 = [0x38029D16, 0x00158500, 0xEE370075]
W39A = [0xC0903C51, 0x20200003]
W000001D760010009 = [0x000001D7, 0x60010009, 0x64021A0A]
PEEK = (0, 0x1010, 0x1020, 0x1090, 0x14E8, 0x14E9)
CASES = (("w38c", W38C), ("w391", W391), ("w38c_391", W38C + W391), ("w39a", W39A), ("w000001d760010009", W000001D760010009))


def copy_e(k, d):
    """s_d <- e_k (mk99's)."""
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def zero_y():
    # mk159's zeroing through src 0 left 0x0400 / 0xFF37: zero a real register instead.
    w = K.asm("ldi s11, #0") + [K.NOP]
    for a in PEEK:
        w += K.store(11, a) + [K.NOP]
    return w


def kit(body):
    w = K.seeds() + zero_y() + K.asm("lde e1, #0x1010", "lde e2, #0x1020", "lde e9, #0x1090") + [K.NOP, K.NOP]
    w += body + [K.NOP] * 12
    w += copy_e(1, 9) + K.out_s(9, 0)
    w += K.out_s(3, 3) + K.out_s(5, 4)
    return w + K.out_e(2, 1) + K.out_e(9, 2)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, body) in enumerate(CASES, 1):
            K.write(out, name, kit(body))
            f.write("%d %s one 20\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out160"))
