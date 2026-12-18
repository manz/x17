"""Sixty-seventh round: does an init loop's x18 count e1 into p1?

An MP3 decoder's init pass loops q 0x7..0xB: 00000018 48800010 000380c4 04000001 (x17: e1 -= 1,
e2 += 1), then 08001017 40010d09 61ff3804 (the S2[31:24] = 0x61 jump, -4 to q 0x7 on p1).  Silicon
ends with R1 two higher than x17's single pass.  If the x18 writes p1 <- (new e1 > 0), the jump
runs one more pass from e1 = 2.  mk11's regs files with e1 = V (seeds 0, p all 0), the x18 alone
(312 bytes): e1 and p1.
  x18_e2, x18_e1, x18_e0      V = 2, 1, 0

    python3 -I mk67.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk11", os.path.join(HERE, "mk11.py"))
M11 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M11)
SW, FL = M11.SW, M11.FL

X18 = [0x00000018, 0x48800010, 0x000380C4, 0x04000001]


def file(e1, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0)) + K.asm("lde e1, #%d" % e1)
    return w + K.asm(*K.p_all(0)) + [K.NOP, K.NOP] + X18 + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, v in enumerate((2, 1, 0), 1):
            K.write(out, "x18_e%d" % v, file(v, i))
            f.write("%d x18_e%d one 312\n" % (i, v))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out67"))
