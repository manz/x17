"""Hundred-and-eighty-fifth round: 990281e3 a0000119 ..'s p9-gated loop (1404), with known Y / X under e3, e4, A6.

Kit 184 on silicon: 990281e3 a0000119 180d2000 1a000006 00004832 303e4000 with p9 clear runs one
step (s5 <- s6, s6 <- 0, e3 += 1, e4 -= 1, A6 += 1, p9 <- 1); with p9 set it repeats e4 + 1 times
(e3 += n, A6 += n, e4 -> 0xFFFF, p9 <- 0) and leaves s5 / s6 from data the kit did not control.
Patterns (written before the word; Y with kitlib's store, X with stx A5, s13):
  Y:[0x1000 + i] = 0x1100 + i, i < 0x40   (e3 walks up from 0x1010)
  Y:[i]          = 0x2200 + i, i < 0x10   (small e4)
  X:[0x260 + i]  = 0x3300 + i, i < 0x10   (A6 walks up from 0x260)
Each file: kitlib's seeds, then e3 0x1010, A6 0x260, e4 E, s5 0x555, s6 0x666, p prog (x17's at
990281e3 a0000119 ..) with p9 as below; the word, 12 nops; slots s5, s6, e3, e4, A6, p9.  Read 24 bytes.
  one       p9 clear, e4 2      (one step)
  loop1     p9 set, e4 0        (one pass)
  loop3     p9 set, e4 2        (three passes)

    python3 -I mk185.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000]
PROG = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)
CASES = (("one", 0, 2), ("loop1", 1, 0), ("loop3", 1, 2))


def patterns():
    w = []
    for i in range(0x40):
        w += K.asm(*K.load24(11, 0x1100 + i)) + [K.NOP] + K.store(11, 0x1000 + i) + [K.NOP]
    for i in range(0x10):
        w += K.asm(*K.load24(11, 0x2200 + i)) + [K.NOP] + K.store(11, i) + [K.NOP]
    for i in range(0x10):
        w += K.asm(*K.load24(13, 0x3300 + i), "lda A5, #%#x" % (0x260 + i), "stx A5, s13") + [K.NOP]
    return w


def kit(p9, e4):
    ps = PROG + ((9,) if p9 else ())
    pre = ["lde e3, #0x1010", "lda A6, #0x260", "lde e4, #%#x" % e4, "ldi s5, #0x555", "ldi s6, #0x666",
           *K.p_all(0), *["x18.pset p%d" % k for k in ps]]
    w = K.seeds() + patterns() + K.asm(*pre) + [K.NOP] * 8
    w += WORD + [K.NOP] * 12
    return w + K.out_s(5, 0) + K.out_s(6, 1) + K.out_e(3, 2) + K.out_e(4, 3) + K.out_a(6, 4) + K.out_p(9, 5)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, p9, e4) in enumerate(CASES, 1):
            K.write(out, name, kit(p9, e4))
            f.write("%d %s one 24\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out185"))
