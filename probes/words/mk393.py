"""Three-hundred-and-ninety-third round: AAC 0xCA6's p2 condition.

Kit 392: C9E CA2 CA6 sets p2 (p all 0), CA6 alone / CA6 CAC CAE CB0 clear it.  0xCA6 (00000162
00000000 00044000 38000000 08000810 300410ac) is x02 mode 1, p<w2[16:13]> = p2, A-slot fn 0
over A<w3[4:0]> = A0 (649's latch of the previous bundle's result), Y read at e<w3[30:27]> = e7.
census.py's _a frame, gen.py seeds, p all 0.
  e7_V        e7 <- V, then 0xCA6 alone (V 0x1070 0x1451 0x4458 0x25c8 0x7fff 0x8000 0xffff 0).
  pre_N       a predecessor right before 0xCA6:  1 C9E   2 CA2   3 CA2 nop   4 C9E nop CA2.
Read 292 bytes.  Wipe first.

    python3 -I mk393.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

C9E = [0x00028A38, 0x66740000, 0x000000A6, 0x4E229380]
CA2 = [0x00400018, 0x19C28000, 0x0002A500, 0x0E003800]
CA6 = [0x00000162, 0x00000000, 0x00044000, 0x38000000, 0x08000810, 0x300410AC]
VALUES = (0x1070, 0x1451, 0x4458, 0x25C8, 0x7FFF, 0x8000, 0xFFFF, 0)
PRE = {1: C9E, 2: CA2, 3: CA2 + [K.NOP], 4: C9E + [K.NOP] + CA2}


def kit(words, extra=()):
    w = C.seeds(False) + K.asm(*extra, *K.p_all(0)) + [K.NOP] + list(words) + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("e7_%x" % v, CA6, ("lde e7, #%#x" % v,)) for v in VALUES]
    rows += [("pre_%d" % n, w + CA6, ()) for n, w in PRE.items()]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, extra) in enumerate(rows, 1):
            K.write(out, name, kit(words, extra))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out393"))
