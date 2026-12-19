"""Hundred-and-twenty-ninth round: x16 mux 0's e write with head[31] = 1.

966 / 968: x16 (S1 / S2 classes 000 / 111) with mux 0 and the head dest s0 writes e<S1[23:20]> <-
#head[20:5] (0 and 0x14E9 measured; both with head[31] = 0).  In a longer program
9c000016 00150000 ec100000 (# = 0, head[31] = 1, ALU a = s<S2[28:25]> = s6, op 5) wrote e1 <- s6
(0x68), not 0.  Each file: seeds (s6 0x623, s9 0x923), e1 = 0x1010, A1 = 0x210; the word; slots
0 / 1 = e1, A1.  Read 8 bytes.
  as_found    9c000016 00150000 ec100000
  imm50       head 9c000a16 (# = 0x50)
  a_s9        S2 f2100000 (a = s9)
  s6_123      as found with s6 = 0x123

    python3 -I mk129.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

CASES = (("as_found", 0x9C000016, 0xEC100000, None), ("imm50", 0x9C000A16, 0xEC100000, None),
         ("a_s9", 0x9C000016, 0xF2100000, None), ("s6_123", 0x9C000016, 0xEC100000, 0x123))


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(head, s2, s6):
    w = K.seeds() + K.asm(*K.p_all(0), "lde e1, #0x1010", "lda A1, #0x210", *(["ldi s6, #%#x" % s6] if s6 else []))
    w += [K.NOP, K.NOP, head, 0x00150000, s2, K.NOP, K.NOP, K.NOP]
    return w + copy_e(1, 12) + K.out_s(12, 0) + K.out_a(1, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, head, s2, s6) in enumerate(CASES, 1):
            K.write(out, name, kit(head, s2, s6))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out129"))
