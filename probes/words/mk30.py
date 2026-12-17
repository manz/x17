"""Thirtieth round: what an x19's s9 reads, and a p-predicated word.

w1c7 (30003019 9a205505 48683602 8e000000) gave s9 = -0x81 / -0x6F under mk11's files, which also
set X:[0x14A4] = 0x777 with A13 = 0x14A4 and Y:0x7F8 = 0x5A5A with e1 = 0x7F8, and s9 = 0 under
mk.py's plain seeds.  Here seeds 0 with one memory input at a time (s9 = 0x923 before):
  s9_x777      X:[A13 = 0x14A4] = 0x777, Y:[e1 = 0x7F8] = 0
  s9_x100      X:[A13] = 0x100, Y:[e1] = 0
  s9_y5a5a     X:[A13] = 0, Y:[e1] = 0x5A5A
  s9_y100      X:[A13] = 0, Y:[e1] = 0x100
  s9_none      both 0
w11e (6de001cb, head p field h[29:26] = 11) changed nothing with p all 0; a decoder saw s9 <- e15.
  w11e_p1_sJ   p all 1, seeds J
All 312 bytes (sweep dump).

    python3 -I mk30.py [OUTDIR]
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
SW, FL, MK = M11.SW, M11.FL, M11.MK

W1C7 = [0x30003019, 0x9A205505, 0x48683602, 0x8E000000]
W11E = [0x6DE001CB]


def s9_file(x, y, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0))
    w += K.asm("ldi s9, #%#x" % y) + K.store(9, 0x7F8) + [K.NOP]
    w += K.asm("lda A20, #0x14a4", "ldi s9, #%#x" % x, "stx A20, s9", "lda A20, #0x340", "lda A13, #0x14a4")
    w += K.asm("lde e1, #0x7f8", "ldi s9, #0x923") + K.asm(*K.p_all(0)) + [K.NOP, K.NOP]
    return w + W1C7 + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("s9_x777", 0x777, 0), ("s9_x100", 0x100, 0), ("s9_y5a5a", 0, 0x5A5A), ("s9_y100", 0, 0x100), ("s9_none", 0, 0)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, x, y in files:
            i += 1
            K.write(out, name, s9_file(x, y, i))
            f.write("%d %s one 312\n" % (i, name))
        for j in (0, 1):
            i += 1
            K.write(out, "w11e_p1_s%d" % j, M11.regs(W11E, j, 1, i))
            f.write("%d w11e_p1_s%d one 312\n" % (i, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out30"))
