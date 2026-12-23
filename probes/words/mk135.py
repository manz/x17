"""Hundred-and-thirty-fifth round: four ste words with a store second, s5 and Y.

0x0F with a class-001 second: e<{w1[0], h[31:29]}> = e3 <- #h[20:5].  In a longer program
66a5dacf / 78a5da8f / 76a5da6f + 20a78202 also stored s5 at Y:[old e3] and changed s5 (0 -> 1,
1 -> 4, 4 -> 0); 62a5daef 20000202 came before them.  Here Y:[0x2ED0 + i] = 0x100 + i (i = 0..15,
through e1), e3 = 0x2ED8 (the old e3, a store target off the words' # range), s5 = 0x55,
s3 = 0x33; one word; slots 0 / 1 = s5, e3.  Then host-peek Y:[0x2ED0..0x2EDF] (4-byte stride
there).  Read 8 bytes.
  w573 62a5daef 20000202   w575 66a5dacf 20a78202   w577 78a5da8f 20a78202   w579 76a5da6f 20a78202

    python3 -I mk135.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORDS = {"w62a5daef20000202": [0x62A5DAEF, 0x20000202], "w66a5dacf20a78202": [0x66A5DACF, 0x20A78202],
         "w78a5da8f20a78202": [0x78A5DA8F, 0x20A78202], "w76a5da6f20a78202": [0x76A5DA6F, 0x20A78202]}


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(word):
    w = K.seeds() + K.asm(*K.p_all(0))
    for i in range(16):
        w += K.asm("ldi s9, #%#x" % (0x100 + i)) + K.store(9, 0x2ED0 + i) + [K.NOP]
    w += K.asm("lde e3, #0x2ed8", "ldi s5, #0x55", "ldi s3, #0x33") + [K.NOP, K.NOP] + word + [K.NOP, K.NOP, K.NOP]
    return w + copy_e(3, 12) + K.out_s(12, 1) + K.out_s(5, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word) in enumerate(WORDS.items(), 1):
            K.write(out, name, kit(word))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out135"))
