"""Thirteenth round: what mk11 left open.

mk11: w210 (00000016 90040000 e0256d0d) stored Y:[e1] <- s13[15:0] and changed no register, as the
S1 class 011 control did; its X side went unread (the p dump rewrites A13 before slot 77).
w198 (26a08694 9203a100) wrote s5 <- R<S[16:13]> = R13 (0x300D, 0x5D27) and nothing else.

w210x_sJ  seeds J, X:[0x14A4] = 0x777, A13 = 0x14A4, s9 = 0x923 (J 0) / 0x4A4A; the bundle, two nops,
          then slot 77 = X:[A13] read at once (x03.tap0 through A13 into s9), the sweep dump.
          0x777: no X store; s9's value: X:[A<S2[12:8]>] <- s<S1[31:28]>.
w210c3x   the same with S1 class 011 (70040000, st2 as measured: source s7).
w198_rV   R13 = V (0x8001, 0xFFFF, 0), the bundle, the sweep dump: s5 sign-extends R or not.
All 312 bytes, one arm.

    python3 -I mk13.py [OUTDIR]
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
SW, FL = M11.SW, M11.FL
XA = M11.XA


def w210x(word, j, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j))
    w += K.asm("lda A20, #%#x" % XA, "ldi s9, #0x777", "stx A20, s9", "lda A20, #0x340", "lda A13, #%#x" % XA)
    w += K.asm("ldi s9, #%#x" % (0x923 if j == 0 else 0x4A4A), "ldi s7, #0x1717")
    w += K.asm(*K.p_all(0)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP]
    w += K.asm("x03.tap0 s9, #13, s0, s0, s0") + [K.NOP] + K.out_s(9, 77)
    return w + list(FL.dump())


def w198(v, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0))
    w += K.asm("rimm R13, #%#x" % v) + K.asm(*K.p_all(0)) + [K.NOP, K.NOP] + M11.W198 + [K.NOP, K.NOP]
    return w + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        def put(name, words):
            nonlocal i
            i += 1
            K.write(out, name, words)
            f.write("%d %s one 312\n" % (i, name))
        for j in (0, 1):
            put("w210x_s%d" % j, w210x(M11.W210, j, i + 1))
        put("w210c3x", w210x(M11.W210_C3, 0, i + 1))
        for v in (0x8001, 0xFFFF, 0):
            put("w198_r%x" % v, w198(v, i + 1))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out13"))
