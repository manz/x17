"""Forty-seventh round: does p3 or p11 suppress a word's writes?

2d0001c3 000001c8 0640c000 50000000 0000c820 a1702810 wrote s4 <- R5 + 1 and e9 <- s11 in kits
(mk41, mk46, p with p3 and p11 clear); in a decoder on silicon, where p3 and p11 were also set,
s4 and e9 were left alone and s13 went 0 -> 8.  mk46's decoder state (R4 = 0x10 added), with:
  w262_full   p1 p2 p3 p5 p7 p9 p10 p11 set (the decoder's p)
  w262_no3    the same with p3 clear
  w262_no11   the same with p11 clear
The word, two nops, the sweep dump (312 bytes).

    python3 -I mk47.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk46", os.path.join(HERE, "mk46.py"))
M46 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M46)
M39, SW, FL = M46.M39, M46.SW, M46.FL

FULL = {1, 2, 3, 5, 7, 9, 10, 11}


def file(ps, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + M39.zeros()
    w += K.asm("ldi s3, #0x10", "ldi s4, #3", "ldi s8, #-15", "ldi s9, #0xa")
    w += K.asm("lde e2, #0x2091", "lde e4, #0x10", "lde e8, #0x28", "lde e9, #0x10", "lde e10, #6", "lde e15, #0x10")
    w += K.asm("rimm R1, #7", "rimm R4, #0x10")
    w += K.asm(*["x18.pset p%d" % k if k in ps else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    return w + M46.W262 + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("w262_full", FULL), ("w262_no3", FULL - {3}), ("w262_no11", FULL - {11})]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ps) in enumerate(files, 1):
            K.write(out, name, file(ps, i))
            f.write("%d %s one 312\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out47"))
