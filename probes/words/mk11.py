"""Eleventh round: two bundles the decoders stop on.

w210  00000016 90040000 e0256d0d: x16 with S1 class 100 (S1[18] = 1) beside S2 class 111.  Read
      as st2 (fact 214) it is Y:[e<S2[24:21]> = e1] <- s<S2[3:0]> = s13 and X:[A<S2[12:8]> = A13]
      <- s<S1[31:28]> = s9, but st2 is measured only under S1 class 011.
      w210_sJ_pP: seeds J, Y:0x7F8 = 0x5A5A, e1 = 0x7F8, X:[0x14A4] = 0x777, A13 = 0x14A4, p all P;
      the bundle, the sweep dump, slot 76 = Y:0x7F8, slot 77 = X:[A13] (x03.tap0 through A13).
      w210c3_s0_p0: the same with S1 class 011 (70040000, the measured st2 shape; source s7).
w198  26a08694 9203a100: a pc14 head (low5 0x14: s<h[24:21]> = s5, #h[20:5] = 0x434, group 3)
      with a class-100 second (S[28:27] = 10, code 1, mode 2, no p destination).  x17 has pc14
      seconds of class 010 and 011 only.
      w198_sJ_pP as w210's files.
All 312 bytes, one arm.

    python3 -I mk11.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk", os.path.join(HERE, "mk.py"))
MK = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(MK)
SW, FL = MK.SW, MK.FL

W210 = [0x00000016, 0x90040000, 0xE0256D0D]
W210_C3 = [0x00000016, 0x70040000, 0xE0256D0D]
W198 = [0x26A08694, 0x9203A100]
XA = 0x14A4


def prep(j):
    w = K.asm("ldi s9, #0x5a5a") + K.store(9, MK.YD) + [K.NOP]
    w += K.asm("lda A20, #%#x" % XA, "ldi s9, #0x777", "stx A20, s9", "lda A20, #0x340", "lda A13, #%#x" % XA)
    return w + K.asm("lde e1, #%#x" % MK.YD, "ldi s9, #%d" % MK.SEED_S9[j])


def regs(word, j, p, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j)) + prep(j)
    w += K.asm(*K.p_all(p)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + list(FL.dump())
    return w + MK.readback() + K.asm("x03.tap0 s9, #13, s0, s0, s0") + [K.NOP] + K.out_s(9, 77)


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        def put(name, words):
            nonlocal i
            i += 1
            K.write(out, name, words)
            f.write("%d %s one 312\n" % (i, name))
        for name, word in (("w210", W210), ("w198", W198)):
            for j, p in ((0, 0), (0, 1), (1, 0)):
                put("%s_s%d_p%d" % (name, j, p), regs(word, j, p, i + 1))
        put("w210c3_s0_p0", regs(W210_C3, 0, 0, i + 1))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out11"))
