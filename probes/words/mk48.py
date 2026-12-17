"""Forty-eighth round: does a wide x02 annul the bundles after it?

In an ALAC decoder on silicon neither 3e9fb2d6 17040004 96000144 (1289: s4 <- e8, e8 <- 0xFD96) nor
the 6-word word after it (1291: s4 <- R5 + 1, e9 <- s11) changed anything, though both write when
run alone; the bundle before them is the 6-word x02 00000002 00022040 0000006c 20000000 10000858
70021085, which did not branch in isolation (mk40).  Here that x02, then two one-syllable
`alu s10, s10, s13, #14` (s13 = 1, s10 = 0) in its slots, then 0x40 more and Y:0x700 = s10:
0x42 = both slots ran, 0x41 = one, 0x40 = both annulled.
  x02_ann       the x02 as is
  x02_ann_p1    the same with p all set
  ctrl          a nop in its place (expect 0x42)
Read 4 bytes.

    python3 -I mk48.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

W259 = [0x00000002, 0x00022040, 0x0000006C, 0x20000000, 0x10000858, 0x70021085]


def file(word, p):
    w = K.seeds() + K.asm("ldi s13, #1", "ldi s10, #0") + K.asm(*K.p_all(p)) + [K.NOP, K.NOP]
    w += word + K.asm(*["alu s10, s10, s13, #14"] * (2 + 0x40))
    return K.program(w + [K.NOP, K.NOP] + K.out_s(10, 0))


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("x02_ann", W259, 0), ("x02_ann_p1", W259, 1), ("ctrl", [K.NOP], 0)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word, p) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(file(word, p))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out48"))
