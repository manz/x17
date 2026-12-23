"""Hundred-and-ninety-sixth round: who stores 0x31 at Y:0x2ECC, and 4c054e17 c037281e ..'s p6 / p7 flip.

Silicon: 40002cc9's dld reads e6 <- Y:[0x2ECC] = 0x31; x17 never writes Y:0x2ECC.  The only e5 <- 0x2ECC is
5405d986's lde (00e02ff8 48010004 ..'s first delay bundle; e5 held 0x31 = s7 = A10 just before), and the second
delay bundle 9c000016 00850003 feb50007 is unknown to x17 beyond e8 <- 0, A7 <- 0.
  st_9d9     Y:[0x2EC0..0x2ECF] and Y:[0x1010 + 0x10 (k - 1)] (each e_k seed) zeroed; e5 0x2ECC, e8
             0x2EC9; 9c000016 00850003 .. alone, 8 nops; slots 0..15 Y:[0x2EC0 + i], 16..30 Y:[e_k seed] k = 1..15,
             31 e5, 32 e8.  132 bytes.
  st_9d8     the same but 5405d986's lde e5 #0x2ECC (5405d986) then 9c000016 00850003 .. back to back, e5 seeded 0x31.
Silicon flips p6 1 -> 0, p7 0 -> 1 across 4c054e17 c037281e .. in the program; kit 186 (seeds) kept them.
  a95_prog   4c054e17 c037281e 81699200 alone, R3 0x480, e9 0x3FE, A6 0x87F, e2 0x31, p prog
             (p6 set, p7 clear); kit 184's 69-slot frame.  276 bytes.
  a95_e9_1   the same with e9 1.
  a95_e9_0   the same with e9 0.
  a95_r3_0   the same as a95_prog with R3 0.
prog: x17's p at 4c054e17 c037281e .. (p0..p4, p6, p8, p10, p12..p14).

    python3 -I mk196.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk184 import full  # noqa: E402

PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)
W_5405D986 = [0x5405D986]
W_9C00001600850003 = [0x9C000016, 0x00850003, 0xFEB50007]
W_4C054E17C037281E = [0x4C054E17, 0xC037281E, 0x81699200]
WATCH = [0x2EC0 + i for i in range(16)] + [0x1010 + 0x10 * k for k in range(15)]


def zero(addr):
    return K.asm("ldi s11, #0") + [K.NOP] + K.store(11, addr) + [K.NOP]


def read_y(addr, slot):
    return K.asm("lde e15, #%#x" % addr) + [K.NOP] + K.asm("ldy s9, e15") + [K.NOP, K.NOP] + K.out_s(9, slot)


def store_kit(words, e5):
    w = K.seeds()
    for a in WATCH:
        w += zero(a)
    w += K.asm("lde e5, #%#x" % e5, "lde e8, #0x2ec9") + [K.NOP] * 4
    for word in words:
        w += word
    w += [K.NOP] * 8 + K.out_e(5, 31) + K.out_e(8, 32)
    for i, a in enumerate(WATCH):
        w += read_y(a, i)
    return w


def a95(over):
    pre = ("rimm R3, #0x480", "lda A6, #0x87f", "lde e2, #0x31", *over)
    return full(W_4C054E17C037281E, 0, PROG_P, pre)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("st_9d9", store_kit((W_9C00001600850003,), 0x2ECC), 132),
        ("st_9d8", store_kit((W_5405D986, W_9C00001600850003), 0x31), 132),
        ("4c054e17c037281e_prog", a95(("lde e9, #0x3fe",)), 276),
        ("4c054e17c037281e_e9_1", a95(("lde e9, #1",)), 276),
        ("4c054e17c037281e_e9_0", a95(("lde e9, #0",)), 276),
        ("4c054e17c037281e_r3_0", a95(("lde e9, #0x3fe", "rimm R3, #0")), 276),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out196"))
