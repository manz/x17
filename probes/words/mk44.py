"""Forty-fourth round: an e1 load, where an x16 call-shaped word goes, and an ALAC loop.

w2070_sJ  0085d039 42142000 01c20020 00000000 (x19, head imm 0x2E81): x17 writes e1 <- 0x2E81; a
          decoder on silicon then stored at 0x2E82 through e1.  mk11's regs files (312 bytes).
w222_*    80025036 01300000 80000000 neither reached its call target nor fell through in mk42.
          Here the main code sits high (q 0x300), and every 8 syllables from q 0 to 0x2F8 holds a
          block storing Y:0x700 = 0x1000 + q / 8 and halting; after the word and two nops come 0x40
          one-syllable adds and Y:0x700 = s10 (0x40 = fell through).  Read 4 bytes.
  w222_p1 / w222_p0   p1 set / clear (p0 always)
w273_*    060411d0 2c987fc6 never returned (mk43).  The same layout as w222_*.

    python3 -I mk44.py [OUTDIR]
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

W2070 = [0x0085D039, 0x42142000, 0x01C20020, 0x00000000]
W222 = [0x80025036, 0x01300000, 0x80000000]
W273 = [0x060411D0, 0x2C987FC6]
MAIN = 0x300


def jmp1(at, to):
    return 0x4020000B | ((to - at) & 0xFFFF) << 5


def image(word, p1):
    q = {}
    for at in range(8, MAIN, 8):
        b = K.asm("ldi s9, #%#x" % (0x1000 + at // 8)) + K.store(9, K.YOUT) + K.asm("x17.halt")
        q.update((at + i, w) for i, w in enumerate(b[:8]))
    q.update({0: jmp1(0, MAIN), 1: K.NOP, 2: K.NOP})
    m = K.seeds() + K.asm("ldi s13, #1", "ldi s10, #0") + K.asm(*K.p_all(0))
    m += K.asm("x18.pset p1" if p1 else "x18.pclr p1") + [K.NOP, K.NOP]
    m += word + [K.NOP, K.NOP] + K.asm(*["alu s10, s10, s13, #14"] * 0x40)
    m += [K.NOP, K.NOP] + K.store(10, K.YOUT) + [K.NOP] + K.asm("x17.halt") + [K.NOP, K.NOP]
    q.update((MAIN + i, w) for i, w in enumerate(m))
    return K.lanes_bin(q)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for j in (0, 1):
            i += 1
            K.write(out, "w2070_s%d" % j, M11.regs(W2070, j, 0, i))
            f.write("%d w2070_s%d one 312\n" % (i, j))
        for name, word, p1 in (("w222_p1", W222, True), ("w222_p0", W222, False), ("w273_p1", W273, True), ("w273_p0", W273, False)):
            i += 1
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(image(word, p1))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out44"))
