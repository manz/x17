"""Hundred-and-twenty-second round: the x04 jump 30a72404 00a0051a 10000000 08300000 80000838 3300001d.

x17 (940 jump to q + 0x28; 276-293 slots): s7 <- Y:[e1] and e1 <- that word (1311), R6 <- it.
In a longer program silicon instead left e1 alone, and by the landing had e4 = 0x14E4 (=
head[26:11]), e5 = 0x480 = Y:[0x14E4], A12 = 0x480, s6 = 0x68 (= Y:[0x1A19] there).
Y cells (through e1 stores): 0x10B1 = 0x1111, 0x14E4 = 0x4801, 0x15E4 = 0x1515, 0x1A19 = 0x6868,
80000003 1ff80280 .. = 0x1B1B.  Registers: e1 = 0x10B1, e4 = 0x2EC1, e5 = 0, A12 = 0x14AE, s6 = s7 = 0, R6 = V.
The word, nops to the landing q + 0x28, then slots 0..7 = s6, s7, e1, e4, e5, A12, R6, e3.
Read 32 bytes.
  r0     R6 = 0
  r100   R6 = 0x100   (addresses that move by 0x100 come from R6 + #)

    python3 -I mk122.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x30A72404, 0x00A0051A, 0x10000000, 0x08300000, 0x80000838, 0x3300001D]
YCELLS = {0x10B1: 0x1111, 0x14E4: 0x4801, 0x15E4: 0x1515, 0x1A19: 0x6868, 0x1B19: 0x1B1B}


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(r6):
    w = K.seeds() + K.asm(*K.p_all(0))
    for a, v in YCELLS.items():
        w += K.asm("ldi s9, #%#x" % v) + K.store(9, a) + [K.NOP]
    w += K.asm("lde e1, #0x10b1", "lde e4, #0x2ec1", "lde e5, #0", "lda A12, #0x14ae", "ldi s6, #0", "ldi s7, #0",
               "rimm R6, #%#x" % r6) + [K.NOP, K.NOP]
    q0 = len(w)
    w += WORD + [K.NOP] * (0x28 - len(WORD)) + [K.NOP, K.NOP]
    assert len(w) == q0 + 0x2A
    w += copy_e(1, 12) + K.out_s(12, 2) + copy_e(4, 12) + K.out_s(12, 3) + copy_e(5, 12) + K.out_s(12, 4)
    w += copy_e(3, 12) + K.out_s(12, 7) + K.out_s(6, 0) + K.out_s(7, 1) + K.out_a(12, 5) + K.out_r(6, 6)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, r6) in enumerate((("r0", 0), ("r100", 0x100)), 1):
            K.write(out, name, kit(r6))
            f.write("%d %s one 32\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out122"))
