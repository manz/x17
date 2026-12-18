"""Hundred-and-tenth round: x0e's ALU immediate.

12a0900e 70869700 (x0e, mux 1: s5 <- #0x480; ALU code 9 = addi at m = 5 into s<S[11:8]> = s7,
b = s<S[31:28]> = s7, a = s<S[7:4]> = s0) took s7 0 -> 8 in a longer program; x17 feeds the
addi # = 0.  S[23:20] = 8 here (S[22:19] = 0).  Each file: seeds, p all 0, s7 = B; the word;
slots 0 / 1 = s7, s5 (8 bytes).
  w_b0      the word, s7 = 0               (# = S[23:20]: 8)
  w_b100    the word, s7 = 0x100           (0x108)
  h3_b0     S[23:20] = 3 (70369700), s7 = 0 (3)
  m0_b0     m = 0 (70841700), s7 = 0       (8 if # does not depend on m)

    python3 -I mk110.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

HEAD = 0x12A0900E
CASES = (("w_b0", 0x70869700, 0), ("w_b100", 0x70869700, 0x100), ("h3_b0", 0x70369700, 0), ("m0_b0", 0x70841700, 0))


def kit(sw, b):
    w = K.seeds() + K.asm(*K.p_all(0)) + K.asm("ldi s7, #%#x" % b, "ldi s5, #0x18") + [K.NOP, K.NOP]
    return w + [HEAD, sw, K.NOP, K.NOP, K.NOP] + K.out_s(7, 0) + K.out_s(5, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, sw, b) in enumerate(CASES, 1):
            K.write(out, name, kit(sw, b))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out110"))
