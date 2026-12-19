"""Hundred-and-sixty-fourth round: the A write of the pc14 c0a294b4 42000043 (1391).

In the AAC program at 0x7DE silicon wrote A7 <- 0x14A5 (the word's #h[20:5]) beside the s5 <- 0 and
p4 <- 1 x17 has.  A7 = A<2 * S[2:0] + h[31]> (S[2:0] = 3, h[31] = 1), as in other forms' A writes?
Each file: seeds (A_k = 0x200 + 0x10k, s5 0x523, R1 0x3001), then A7 = 0x777, p1..p15 = P; the word;
three nops; slots 0..14 = A1..A15, 15 = s5, 16 = R1, 17 = p4.  Read 72 bytes.
  w_p0 / w_p1   c0a294b4 42000043 (the program's), p all 0 / all 1
  s2_p0         c0a294b4 42000042 (S[2:0] = 2: A5 by the rule)
  h0_p0         40a294b4 42000043 (h[31] = 0: A6 by the rule)

    python3 -I mk164.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W = [0xC0A294B4, 0x42000043]
CASES = (("w_p0", W, 0), ("w_p1", W, 1), ("s2_p0", [0xC0A294B4, 0x42000042], 0), ("h0_p0", [0x40A294B4, 0x42000043], 0))


def kit(word, p):
    w = K.seeds() + K.asm(*K.p_all(p), "lda A7, #0x777") + [K.NOP, K.NOP] + word + [K.NOP, K.NOP, K.NOP]
    w += K.out_s(5, 15) + K.out_r(1, 16)
    for k in range(1, 16):
        w += K.out_a(k, k - 1)
    return w + K.out_p(4, 17)  # last: out_p writes A13


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word, p) in enumerate(CASES, 1):
            K.write(out, name, kit(word, p))
            f.write("%d %s one 72\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out164"))
