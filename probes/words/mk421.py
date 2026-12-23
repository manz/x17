"""Four-hundred-and-twenty-first round: a run of words from the route's own registers.

Silicon sets p7 between 98851016 00000530 .. and 40146890 4216014e (ck37, ck43), and checkpoint 98851016 00000530 .. matched x17 in every
register.  Kits 419 / 420 ran these words from seeds and never set p7.  Here every register is
x17's route value at 08856819 00004502 .. (98851016 00000530 .. and 00162890 42160032 applied), and the cells the stretch reads are the
route's (X:[0] = 0, Y:[0x13BA] = 1, Y:[0x10A2] = Y:[0x10AD] = 0).  census.py's _a frame:
  one        08856819 00004502 .. alone
  seq        08856819 00004502 .., a0157010 4014013b, 8016310b, 00000017 17008000 .. in order
  seq_y0     seq with Y:[0x13BA] = 0 (8016310b's load, A12 <- 0)
  seq_p7     seq from p7 = 1: whether the stretch clears it
Read 292 bytes.  Wipe first.

    python3 -I mk421.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

W0885681900004502 = [0x08856819, 0x00004502, 0xB801F103, 0x89D20001]
SEQ = W0885681900004502 + [0xA0157010, 0x4014013B, 0x8016310B, 0x00000017, 0x17008000, 0xA0000162]

S = [0, 0x30, 0x33, 4, 3, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]
E = [0x10A2, 0, 0x2ECA, 0x10A2, 0, 0, 0, 0x1450, 0x10BC, 0x285A, 0x30, 0x3A0, 0x400, 0xFFFF, 0]
R = [0, 0, 0, 0x31, 1, 0, 0x3A0, 0x400, 0x30, 0, 0, 0, 0x110, 0, 0]
A = [0x400, 0, 0x31, 0, 0x3A0, 0x13C7, 1, 0x31, 1, 0x31, 2, 0x1346, 0, 0, 7]
P0 = (6, 7, 9, 14)


def frame(y13ba, p7):
    w = []
    for addr, v in ((0x13BA, y13ba), (0x10A2, 0), (0x10AD, 0)):
        w += K.asm("ldi s2, #%#x" % v) + [K.NOP] + K.store(2, addr) + [K.NOP]
    w += K.asm("lda A1, #0", "ldi s2, #0") + [K.NOP] + K.asm("stx A1, s2") + [K.NOP]
    clear = [k for k in P0 if not (k == 7 and p7)]
    w += K.asm(*K.p_all(1, skip=clear), *["x18.pclr p%d" % k for k in clear])
    lines = []
    for k in range(1, 16):
        if k != 13:
            lines += K.load24(k, S[k - 1])
        lines += ["lde e%d, #%#x" % (k, E[k - 1]), "rimm R%d, #%#x" % (k, R[k - 1]),
                  "lda A%d, #%#x" % (k, A[k - 1])]
    return w + K.asm(*lines, "ldi s13, #0") + [K.NOP]


def kit(words, y13ba=1, p7=0):
    body, _ = C.dump_a()
    return frame(y13ba, p7) + words + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("one", kit(W0885681900004502)), ("seq", kit(SEQ)), ("seq_y0", kit(SEQ, y13ba=0)), ("seq_p7", kit(SEQ, p7=1))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out421"))
