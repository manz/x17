"""Hundred-and-forty-ninth round: 1370's x01, its A lane.

Kit 148: 989e59c1 00000502 a8010280 c0500020 00b40000 00200900 00000000 left A5 = A1 - 0x5A (seed
0x210 -> 0x1B6; a longer program 0x68 -> 0xE).  0x5A = w4[23:17]; w3[9:5] = 1 and w3[24:20] = 5 are
the field guesses for the source and destination A.  Each file: X / Y scrubbed, seeds, p all 0,
A5 = A6 = 0x777 unless named; the word (variant); slots 0 / 1 = A5, A6.  Read 8 bytes.
  a1_300   A1 = 0x300                       (A5 0x2A6)
  i5b      w4 = 00b60000 (i = 0x5B)         (A5 0x1B5)
  src2     w3 = c0500040 (w3[9:5] = 2)      (A5 = A2 0x220 - 0x5A = 0x1C6)
  dst6     w3 = c0600020 (w3[24:20] = 6)    (A6 0x1B6, A5 0x777)

    python3 -I mk149.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

BASE = [0x989E59C1, 0x00000502, 0xA8010280, 0xC0500020, 0x00B40000, 0x00200900, 0x00000000]
CASES = (("a1_300", {}, 0x300), ("i5b", {4: 0x00B60000}, None), ("src2", {3: 0xC0500040}, None), ("dst6", {3: 0xC0600020}, None))


def kit(change, a1):
    word = list(BASE)
    for k, v in change.items():
        word[k] = v
    pre = ["lda A5, #0x777", "lda A6, #0x777"] + (["lda A1, #%#x" % a1] if a1 else [])
    w = K.seeds() + K.asm(*K.p_all(0), *pre) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP, K.NOP]
    return w + K.out_a(5, 0) + K.out_a(6, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, change, a1) in enumerate(CASES, 1):
            K.write(out, name, kit(change, a1))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out149"))
