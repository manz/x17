"""Hundred-and-forty-sixth round: the s write of a class-011 pair with an e destination.

00600010 6044d030 (0x10, S class 011, S[7] = 0, S[6:3] = 6: e6 <- #h[20:5] = 0) also wrote
s<h[24:21]> = s3 <- 0 in a longer program; x17 stops after the e write.  1342's 60449000 pair
(A destination) writes s <- #.  Each file: seeds, p all 0, s3 = 0x777, e6 = 0x1060, A0-side
X:[0] = 0x123 (through A20); the word; slots 0 / 1 = s3, e6.  Read 8 bytes.
  imm0    as found (# = 0)
  imm50   head 00600a10 (# = 0x50)   (s3 0x50 if s <- #; 0 if a constant; 0x123 if X:[A0])

    python3 -I mk146.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(head):
    w = K.seeds() + K.asm(*K.p_all(0), "lda A20, #0", "ldi s9, #0x123", "stx A20, s9", "ldi s3, #0x777", "lde e6, #0x1060")
    w += [K.NOP, K.NOP, head, 0x6044D030, K.NOP, K.NOP, K.NOP]
    return w + copy_e(6, 12) + K.out_s(12, 1) + K.out_s(3, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, head) in enumerate((("imm0", 0x00600010), ("imm50", 0x00600A10)), 1):
            K.write(out, name, kit(head))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out146"))
