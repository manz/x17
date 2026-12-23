"""Ninth round: three more unmodelled bundles.

w20c  22029490 23b98000: ldi2 (low5 0x10, S class 001) with the Y-store second (Y:[e<S[28:25]>]
      <- s<S[24:21]>, S[20:19] = 11) plus S[16:15] = 11, which no measured row has; the head
      loads A<h[29:25]> = A17 <- #0x14A4.
      w20c_sJ: set J seeds, Y:0x7F8 = 0x5A5A, e1 = 0x7F8, X:[0x14A4] = 0x777; then the sweep dump,
      slot 76 = Y:0x7F8, slot 77 = X:[A17] (x03.tap0 through A17: 0x777 iff A17 = 0x14A4).
w735  45e000cb: jmp mode 15 on p<[28:26]> = p1, imm 6.  972: falls through on p clear; 983: a
      taken 15 ran its slots then wedged in a kit; 1004: a taken mode 12 lands at q + imm live.
      w735_pP: p1 = P, then the bundle and 64 one-syllable `alu s14, s14, s13, #14` (s13 = 1,
      s14 = 0), then the dump: s14 = 64 means no jump; 64 - (imm - 3) = 61 means slots + q + 6.
      w735m12_p0: mode 12 (0x458000cb) on p1 clear, 1004's live rule, as the control.
w158  00025199 10b40000 2be40000 11a06c01: x19, w1 class 000, w2 class 001, w3 class 000.
      w158_rJ_pP as mk.py's regs files (plus slots 76/77), w158_fP as its flow files.
All 312 bytes except the f files (448), one arm.

    python3 -I mk9.py [OUTDIR]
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

W20C = [0x22029490, 0x23B98000]
W45E000CB = [0x45E000CB]
W735_M12 = [0x458000CB]
W158 = [0x00025199, 0x10B40000, 0x2BE40000, 0x11A06C01]
SLED = 64


def readbacks():
    w = MK.readback()
    return w + K.asm("x03.tap0 s9, #17, s0, s0, s0") + [K.NOP] + K.out_s(9, 77)


def prep(j):
    w = K.asm("ldi s9, #0x5a5a") + K.store(9, MK.YD) + [K.NOP]
    w += K.asm("lda A20, #0x14a4", "ldi s9, #0x777", "stx A20, s9", "lda A20, #0x340")
    return w + K.asm("lde e1, #%#x" % MK.YD, "ldi s9, #%d" % MK.SEED_S9[j])


def regs(word, j, p, index, prepped):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(j))
    w += prep(j) if prepped else []
    return (w + K.asm(*K.p_all(p)) + [K.NOP, K.NOP] + word + [K.NOP, K.NOP] + list(FL.dump())
            + readbacks())


def jmp(word, p, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0))
    w += K.asm(*K.p_all(0)) + (K.asm("x18.pset p1") if p else [])
    w += K.asm("ldi s13, #1", "ldi s14, #0") + [K.NOP, K.NOP] + word
    w += K.asm(*["alu s14, s14, s13, #14"] * SLED)
    return w + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        def put(name, words, n=312):
            nonlocal i
            i += 1
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))
        for j in (0, 1):
            put("w20c_s%d" % j, regs(W20C, j, 1, i + 1, True))
        for p in (0, 1):
            put("w45e000cb_p%d" % p, jmp(W45E000CB, p, i + 1))
        put("w735m12_p0", jmp(W735_M12, 0, i + 1))
        for j, p in ((0, 0), (0, 1), (1, 1)):
            put("w158_r%d_p%d" % (j, p), regs(W158, j, p, i + 1, True))
        for p in (0, 1):
            i += 1
            with open(os.path.join(out, "w158_f%d.bin" % p), "wb") as g:
                g.write(MK.flow("w158", W158, p))
            f.write("%d w158_f%d one 448\n" % (i, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out9"))
