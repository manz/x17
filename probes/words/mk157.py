"""Hundred-and-fifty-seventh round: the A write of x02 00000002 00000310 00040000 10080000 00000808 c1040800.

x17 runs its A slot (403: A<w2[21:17]> = A2 <- agu_xr(...) = 1); in a longer program A2 stayed 0
(A4 was 1 already).  Each file: seeds, p all 0, A1..A6 = 0x55, s1 = 0x400, R1 = 0xE0; the word;
slots 0..5 = A1..A6, 6 / 7 = s1, R1.  Read 32 bytes.
  one

    python3 -I mk157.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x00000002, 0x00000310, 0x00040000, 0x10080000, 0x00000808, 0xC1040800]


def kit():
    w = K.seeds() + K.asm(*K.p_all(0), *["lda A%d, #0x55" % k for k in range(1, 7)], "ldi s1, #0x400", "rimm R1, #0xe0")
    w += [K.NOP, K.NOP] + WORD + [K.NOP, K.NOP, K.NOP]
    w += K.out_s(1, 6) + K.out_r(1, 7)
    for k in range(1, 7):
        w += K.out_a(k, k - 1)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        K.write(out, "one", kit())
        f.write("1 one one 32\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out157"))
