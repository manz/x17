"""Thirty-first round: a p11 branch's landing, an MP3 word, and an x19's s9 with both inputs.

w11e_*   6de001cb (low5 0x0B, h[29:26] = 11, imm 0xE) ran away with p all 1 and did nothing with p
         all 0.  Here the word at W, two nops, then 0x30 one-syllable `alu s10, s10, s13, #14`
         (s13 = 1, s10 = 0) and the readout: slot 0 = s10 counts the adds from the landing on
         (0x30 = fell through; fewer = jumped forward past that many).  Read 4 bytes.
  w11e_only11   p11 set, the rest clear
  w11e_no11     p11 clear, the rest set
w2b9_sJ  42226ff7 003c001e 8566960a (an MP3 decoder stops on it): mk11's regs files (312 bytes).
s9_*     30003019 9a205505 48683602 8e000000: mk30's layout (seeds 0, A13 = 0x14A4, e1 = 0x7F8),
         s9 = S before, X:[A13] = X and Y:[e1] = Y.  mk20 (X 0x777, Y 0x5A5A, S 0x923) gave
         -0x81; one input alone gave 0x1A25.  312 bytes.

    python3 -I mk31.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk30", os.path.join(HERE, "mk30.py"))
M30 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M30)
M11 = M30.M11
SW, FL = M30.SW, M30.FL

W11E = [0x6DE001CB]
W2B9 = [0x42226FF7, 0x003C001E, 0x8566960A]
S9 = [("s9_x777_y5a5a", 0x777, 0x5A5A, 0x923), ("s9_x100_y100", 0x100, 0x100, 0x923),
      ("s9_x200_y100", 0x200, 0x100, 0x923), ("s9_x100_y200", 0x100, 0x200, 0x923),
      ("s9_x777_y5a5a_s0", 0x777, 0x5A5A, 0)]


def branch(set_p):
    w = K.seeds() + K.asm("ldi s13, #1", "ldi s10, #0")
    w += K.asm(*["x18.pset p%d" % k if k in set_p else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    w += W11E + [K.NOP, K.NOP] + K.asm(*["alu s10, s10, s13, #14"] * 0x30)
    return K.program(w + [K.NOP, K.NOP] + K.out_s(10, 0))


def s9_file(x, y, s, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0))
    w += K.asm("ldi s9, #%#x" % y) + K.store(9, 0x7F8) + [K.NOP]
    w += K.asm("lda A20, #0x14a4", "ldi s9, #%#x" % x, "stx A20, s9", "lda A20, #0x340", "lda A13, #0x14a4")
    w += K.asm("lde e1, #0x7f8", "ldi s9, #%#x" % s) + K.asm(*K.p_all(0)) + [K.NOP, K.NOP]
    return w + M30.W1C7 + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, ps in (("w11e_only11", {11}), ("w11e_no11", set(range(1, 16)) - {11})):
            i += 1
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(branch(ps))
            f.write("%d %s one 4\n" % (i, name))
        for j in (0, 1):
            i += 1
            K.write(out, "w2b9_s%d" % j, M11.regs(W2B9, j, 0, i))
            f.write("%d w2b9_s%d one 312\n" % (i, j))
        for name, x, y, s in S9:
            i += 1
            K.write(out, name, s9_file(x, y, s, i))
            f.write("%d %s one 312\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out31"))
