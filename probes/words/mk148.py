"""Hundred-and-forty-eighth round: 1370's x01 and A5.

989e59c1 00000502 a8010280 c0500020 00b40000 00200900 00000000 (R6 <- R3 + #0x13CB, e5 <- the same,
1370) also left A5 = 0xE in a longer program.  head[8:5] = 0xE; Y there also held 0xE at 0x12A1 and
0x26D1.. .  Each file: X / Y scrubbed by the host, seeds, p all 0, A5 = 0x777; the word; slots 0 / 1
/ 2 = A5, e5, R6.  Read 12 bytes.
  as_found   (A5 0xE with Y zeroed: a head field; 0: a read)
  h85_3      head 989e5861 (head[8:5] = 3)

    python3 -I mk148.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

REST = [0x00000502, 0xA8010280, 0xC0500020, 0x00B40000, 0x00200900, 0x00000000]


def copy_e(k, d):
    return [(0x2D25D9CF & ~(0xF << 21)) | d << 21, 0x20000004 | k << 5, K.NOP]


def kit(head):
    w = K.seeds() + K.asm(*K.p_all(0), "lda A5, #0x777") + [K.NOP, K.NOP, head] + REST + [K.NOP, K.NOP, K.NOP]
    return w + K.out_r(6, 2) + copy_e(5, 12) + K.out_s(12, 1) + K.out_a(5, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, head) in enumerate((("as_found", 0x989E59C1), ("h85_3", 0x989E5861)), 1):
            K.write(out, name, kit(head))
            f.write("%d %s one 12\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out148"))
