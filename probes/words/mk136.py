"""Hundred-and-thirty-sixth round: x17rsub op 2's s write.

1020: aba00017 0310a812 26000104 (x17rsub, op S1[14:12] = 2) runs op 0's writes (A, R<S2[8:5]> = R8
<- #, p<S1[7:4]> <- 0) and wrote s<S1[22:19]> = s2 <- 0 in its frame.  In a longer program it
wrote s2 = 0x20.  Op 5 of this form is b - a with b = #S1[11:8] (8 here) and a = s<S2[28:25]> = s3;
0x20 = 8 << 2 and 1020's 0 fits a large a.  Each file: seeds, p all 0, s3 = A3; the word; slots
0 / 1 = s2, R8.  Read 8 bytes.
  a0, a1, a2, a3, a323   s3 = 0, 1, 2, 3, 0x323
  w204                   S2 26000204 (S2[10:3] = 0x40), s3 = 2

    python3 -I mk136.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

HEAD, S1 = 0xABA00017, 0x0310A812
CASES = [("a%x" % v, 0x26000104, v) for v in (0, 1, 2, 3, 0x323)] + [("w204", 0x26000204, 2)]


def kit(s2w, a):
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s3, #%#x" % a, "ldi s2, #0x777") + [K.NOP, K.NOP]
    return w + [HEAD, S1, s2w, K.NOP, K.NOP, K.NOP] + K.out_s(2, 0) + K.out_r(8, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, s2w, a) in enumerate(CASES, 1):
            K.write(out, name, kit(s2w, a))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out136"))
