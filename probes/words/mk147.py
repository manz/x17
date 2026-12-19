"""Hundred-and-forty-seventh round: ste's s mux on a class-001 second.

757 (class-011 seconds): s<h[24:21]> <- mux w1[2:1]: 1 R<h[28:25]>, 2 e<w1[8:5]>.  1364 measured
mux 1 on class-001 seconds (20000202 / 20a78202).  a025d8ef 200000a4 (mux 2, e<w1[8:5]> = e5,
whose e write is e<{w1[0], h[31:29]}> = e5 <- #) left s1 = the old e5 (0x480) in a longer program.
Each file: seeds, p all 0, s1 = 0x777, e5 = 0x300, e3 = 0x333, A12 = 0x500; the word; slots 0 / 1 =
s1, e5.  Read 8 bytes.
  e5      a025d8ef 200000a4      (s1 0x300: old e5)
  e3      a025d8ef 20000064      (w1[8:5] = 3: s1 0x333)

    python3 -I mk147.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(w1):
    w = K.seeds() + K.asm(*K.p_all(0), "ldi s1, #0x777", "lde e5, #0x300", "lde e3, #0x333", "lda A12, #0x500")
    w += [K.NOP, K.NOP, 0xA025D8EF, w1, K.NOP, K.NOP, K.NOP]
    return w + copy_e(5, 12) + K.out_s(12, 1) + K.out_s(1, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w1) in enumerate((("e5", 0x200000A4), ("e3", 0x20000064)), 1):
            K.write(out, name, kit(w1))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out147"))
