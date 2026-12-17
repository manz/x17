"""Twenty-fourth round: which p conditions the x16 jump 00008496 0b000006 00003c00?

mk23: taken with p all 1, falls through with p all 0; x17 reads no p in it (S1[8:5] = 0).  Here
the same marker layout (Y:0x702 = 0x2222 only on a fall-through, Y:0x704 = 0x3333 either way),
with one p flipped against the rest.
  only11      p11 set, the others clear
  all_but11   p11 clear, the others set
  only0b      p11 clear, p1/p2/p8 set (S1[27:24] = 1011 read as a mask)
Read 8 bytes.

    python3 -I mk24.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk23", os.path.join(HERE, "mk23.py"))
M23 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M23)


def file(set_p):
    w = K.seeds() + K.asm("ldi s9, #0x5a5a")
    for a in (0x701, 0x702, 0x703, 0x704, 0x705):
        w += K.store(9, a) + [K.NOP]
    w += K.asm("ldi s9, #0x1111") + K.store(9, 0x700) + [K.NOP]
    w += K.asm(*["x18.pset p%d" % k if k in set_p else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    at = len(w)
    w += M23.W10E + [K.NOP, K.NOP] + K.asm("ldi s9, #0x2222") + K.store(9, 0x702) + [K.NOP]
    w += [K.NOP] * (at + 0x1E - len(w))
    w += K.asm("ldi s9, #0x3333") + K.store(9, 0x704) + [K.NOP]
    return K.program(w)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("only11", {11}), ("all_but11", set(range(1, 16)) - {11}), ("only0b", {1, 2, 8})]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, ps) in enumerate(files, 1):
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(file(ps))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out24"))
