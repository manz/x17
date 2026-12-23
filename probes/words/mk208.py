"""Two-hundred-and-eighth round: does a load into s0 decide 549a096d's ptst p5 (549a096d)?

fp23: in the program the ptst gives p5 0 with s1 0x64 (kits 194 / 205 - 207: p5 1).  x17 reads
it as s1 against s0, and kits found s0 reads 0 "whatever is loaded" (by ldi).  In the program the
loop's slot 40003ba9 is dld s0, A0, s0, e13 (40003ba9) over Y:[0x2EC9] = 0x11F, and 404003aa is
ldy.r s0: a load may land in s0 where ldi does not.  Each file: seeds, p prog (p0..p4, p6, p8,
p10, p12..p14), Y:[0x2EC9] <- V by 9c000016 00850003 ..'s store (9c000016 00850003 feb50007: Y:[e5] <- s7),
e13 0x2EC9, then dld (or not), ldi s1 #0x64, ptst, br p5 +0x25; the fall-through sets s12 2 and
the br target s12 3; then kit 177's readout (s12 slot 11, p5 slot 58).  Read 276 bytes.
  dld_11f   V 0x11F, dld
  dld_10    V 0x10, dld
  dld_64    V 0x64, dld
  no_dld    V 0x11F, no dld

    python3 -I mk208.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk175 import jmp17  # noqa: E402
from mk177 import readout  # noqa: E402

LDI, PTST, BR, DLD = 0xF2200C8B, 0x549A096D, 0x14012808, 0x40003BA9
STORE = [0x9C000016, 0x00850003, 0xFEB50007]
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)
OUT = 0x100


def frame(v, dld):
    pre = ["ldi s12, #0", *mk180.p_lines(0, PROG_P), "lde e5, #0x2ec9", "ldi s7, #%#x" % v]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + STORE + [K.NOP, K.NOP]
    w += K.asm("lde e13, #0x2ec9") + [K.NOP, K.NOP]
    w += ([DLD] if dld else []) + [LDI, PTST, BR]
    br = len(w) - 1
    w += [K.NOP, K.NOP] + K.asm("ldi s12, #2")
    w += jmp17(OUT - len(w))
    w += [K.NOP] * (br + 0x25 - len(w)) + K.asm("ldi s12, #3")
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("dld_11f", frame(0x11F, True)),
        ("dld_10", frame(0x10, True)),
        ("dld_64", frame(0x64, True)),
        ("no_dld", frame(0x11F, False)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out208"))
