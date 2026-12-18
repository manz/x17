"""Ninety-third round: does an alu with code 0x22 into s0 transfer control?

41085445 (alu.m s0, s10, s0, #0x22, #0x2, #0x1) and 42085445 (the same with #0x4).  Code 0x22 at
m 2 is fact 783's stream-control op (enable over a = s12, b = s14; s14 bits 2:1 = 11 "starts
elsewhere").  Each file: seeds, p all 0, s10 = V, the word, two nops, then the fall-through tag
s11 <- 0xF into slot 0 and halt.  A hang or a missing tag means control left; the liveq then
says where.  8 bytes.
  a_s10_1 / a_s10_0 / a_s10_6   41085445 with s10 = 1, 0, 6
  b_s10_1                       42085445 with s10 = 1

    python3 -I mk93.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402


def kit(word, s10):
    w = K.seeds() + K.asm(*K.p_all(0)) + K.asm("ldi s11, #0", "ldi s10, #%d" % s10) + [K.NOP, K.NOP]
    w += [word, K.NOP, K.NOP] + K.asm("ldi s11, #0xf") + [K.NOP] + K.out_s(11, 0)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("a_s10_1", 0x41085445, 1), ("a_s10_0", 0x41085445, 0), ("a_s10_6", 0x41085445, 6), ("b_s10_1", 0x42085445, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word, v) in enumerate(files, 1):
            K.write(out, name, kit(word, v))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out93"))
