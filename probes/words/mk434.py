"""Four-hundred-and-thirty-fourth round: 1ca00018 0013e306 .. and 3282ad57 9802a076 .. from the route's registers.

ck44 matched x17 at 1ca00018 0013e306 ..; at 0x10DF (ck46) silicon has e4 0x3FC, A12 0x483 and e1 = s9 0x2ECE
where x17 has 0x3FD, 0x482 and c0000003 20006800 ..: one more e4 / A12 step and an e1 write.  Kit 433 ran both
words from seeds with no such effects.  Every register here is x17's route value at 1ca00018 0013e306 ..;
X:[0x480 ..] hold 0 as on silicon.  census.py's _a frame:
  d8         1ca00018 0013e306 .. alone
  dc         3282ad57 9802a076 .. alone (A12 = 0x481, as after 1ca00018 0013e306 ..)
  d8dc       1ca00018 0013e306 .. then 3282ad57 9802a076 ..
Read 292 bytes.  Wipe first.

    python3 -I mk434.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

S = [0x8, 0x30, 0x0, 0x4, 0x0, 0x0, 0x480, 0x1, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0]
E = [0x10A2, 0x400, 0x13C8, 0x3FE, 0x12A2, 0x12A6, 0x0, 0x0, 0x0, 0x285A, 0x30, 0x3A0, 0x0, 0xFFFF, 0x0]
R = [0x0, 0x1, 0x13BC, 0x480, 0x1, 0x0, 0x3A0, 0x400, 0x30, 0x0, 0x400, 0x0, 0x110, 0x0, 0x0]
A = [0x400, 0x0, 0x31, 0x480, 0x3A0, 0x13C7, 0x1, 0x480, 0x1, 0x0, 0x2, 0x480, 0x0, 0x0, 0x7]
P0 = (9, 14)

D8 = [0x1CA00018, 0x0013E306, 0x80000000, 0xA006002B]
DC = [0x3282AD57, 0x9802A076, 0xC6044D01]


def frame(a12):
    w = []
    for addr in range(0x480, 0x484):
        w += K.asm("lda A1, #%#x" % addr, "ldi s2, #0") + [K.NOP] + K.asm("stx A1, s2") + [K.NOP]
    w += K.asm(*K.p_all(1, skip=P0), *["x18.pclr p%d" % k for k in P0])
    a = list(A)
    a[11] = a12
    lines = []
    for k in range(1, 16):
        if k != 13:
            lines += K.load24(k, S[k - 1])
        lines += ["lde e%d, #%#x" % (k, E[k - 1]), "rimm R%d, #%#x" % (k, R[k - 1]), "lda A%d, #%#x" % (k, a[k - 1])]
    return w + K.asm(*lines, "ldi s13, #0") + [K.NOP]


def kit(words, a12=0x480):
    body, _ = C.dump_a()
    return frame(a12) + words + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("d8", kit(D8)), ("dc", kit(DC, 0x481)), ("d8dc", kit(D8 + DC))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out434"))
