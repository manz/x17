"""Hundred-and-thirty-third round: do the two x04s of 1353 / 1361 load A8 with their Y word?

In a longer program 10004004 00000582 00100000 20000000 00000839 32060000 (1361) left A8 = 1, the Y
word it gives s7 / e4.  w4[11:8] = 8 there and in 1353's 30a72404 .. 80000838 3300001d.
Each file: seeds, p all 0, A8 = 0x777, Y:[0x300] = 0x4321 (through e1); e1 = e4 = 0x300; the word;
slots 0 / 1 = A8, s7.  Read 8 bytes.  A8 0x4321: A8 <- the Y word.
  w1361, w1353

    python3 -I mk133.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORDS = {"w1361": [0x10004004, 0x00000582, 0x00100000, 0x20000000, 0x00000839, 0x32060000],
         "w1353": [0x30A72404, 0x00A0051A, 0x10000000, 0x08300000, 0x80000838, 0x3300001D]}


def kit(word, jump):
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s9, #0x4321") + K.store(9, 0x300) + [K.NOP]
    w += K.asm("lde e1, #0x300", "lde e4, #0x300", "lda A8, #0x777", "ldi s7, #0") + [K.NOP, K.NOP]
    q0 = len(w)
    w += word
    w += [K.NOP] * ((q0 + 0x28 - len(w)) if jump else 3) + [K.NOP, K.NOP]
    return w + K.out_a(8, 0) + K.out_s(7, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word) in enumerate(WORDS.items(), 1):
            K.write(out, name, kit(word, name == "w1353"))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out133"))
