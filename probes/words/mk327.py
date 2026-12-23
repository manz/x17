"""Three-hundred-and-twenty-seventh round: 80000019 28cc020e ..'s jump target and predicate.

Kit 326: 80000019 28cc020e 000d0000 fa000001 at q 0x400 with p1 .. p15 all 1 landed in
the nop run ending at 00000017 96330060 .. (marker 3); with p all 0 it fell through.  Here the run from q 0x500
to 00000017 96330060 .. is a slide of s9 <- s9 + s13 (s13 = 1, s9 = 0 before the word), so the out at 00000017 96330060 ..
gives 0xEA6 - target.  A fall-through writes 0xFFFF.
  all       p1 .. p15 all 1.
  p_K       p<K> alone set (K 1 .. 15).
Out s9 (slot 0).  Read 4 bytes.

    python3 -I mk327.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W8000001928CC020E = [0x80000019, 0x28CC020E, 0x000D0000, 0xFA000001]
AT, SLIDE, END = 0x400, 0x500, 0xEA6


def kit(ps):
    w = K.seeds() + K.asm(*K.p_all(0)) + K.asm(*("x18.pset p%d" % k for k in ps))
    w += K.asm("ldi s13, #1", "ldi s9, #0") + [K.NOP]
    w += [0x4020000B | ((AT - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    w += [K.NOP] * (AT - len(w)) + W8000001928CC020E + [K.NOP] * 6
    w += K.asm("ldi s9, #-1") + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")
    assert len(w) <= SLIDE
    w += [K.NOP] * (SLIDE - len(w))
    w += K.asm("alu s9, s9, s13, #14") * (END - SLIDE)
    return w + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("all", range(1, 16))] + [("p_%d" % k, [k]) for k in range(1, 16)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ps) in enumerate(files, 1):
            K.write(out, name, kit(ps))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out327"))
