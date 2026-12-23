"""Four-hundred-and-forty-first round: a run of words from the route's registers.

ck49: at 609e4004 0044053a ..'s arrival silicon has p7 = 0 and s1 = R1 = 0x20, x17 p7 1, s1 8, R1 0; ck45
matched at 5d1d016d.  Between them: 5d1d016d (ptst p7), 1c005808 (br on p7 to 609e4004 0044053a ..), its slots
4300028a / 60a739d7 0d000500 .., and 000101c2 00000000 .. on the fall-through.  Here every register is x17's route value at
5d1d016d and the words sit at their own offsets, so taken or not both paths reach the dump at
609e4004 0044053a ..'s place.  census.py's _a frame:
  run        a run of words
  ptst       5d1d016d alone (then nops to the dump)
  run_p7     run from p7 = 1
Read 292 bytes.  Wipe first.

    python3 -I mk441.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

S = [0x8, 0x30, 0x0, 0x4, 0x0, 0x0, 0x480, 0x1, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0, 0x0]
E = [0x10A2, 0x400, 0x13C8, 0x2ED8, 0x12A2, 0x12A6, 0x0, 0x0, 0x0, 0x285A, 0x30, 0x3A0, 0x0, 0xFFFF, 0x0]
R = [0x0, 0x1, 0x13BC, 0x480, 0x1, 0x0, 0x3A0, 0x400, 0x30, 0x0, 0x400, 0x0, 0x110, 0x0, 0x0]
A = [0x400, 0x0, 0x31, 0x480, 0x3A0, 0x13C7, 0x1, 0x480, 0x1, 0x0, 0x2, 0x880, 0x0, 0x0, 0x7]
P0 = (7, 9, 14)

RUN = [0x5D1D016D, 0x1C005808, 0x4300028A, 0x60A739D7, 0x0D000500, 0x000E0010,
       0x000101C2, 0x00000000, 0x0000E000, 0x00080000, 0x00000808, 0xC0000024]


def frame(p7):
    p0 = tuple(k for k in P0 if not (k == 7 and p7))
    w = K.asm(*K.p_all(1, skip=p0), *["x18.pclr p%d" % k for k in p0])
    lines = []
    for k in range(1, 16):
        if k != 13:
            lines += K.load24(k, S[k - 1])
        lines += ["lde e%d, #%#x" % (k, E[k - 1]), "rimm R%d, #%#x" % (k, R[k - 1]), "lda A%d, #%#x" % (k, A[k - 1])]
    return w + K.asm(*lines, "ldi s13, #0") + [K.NOP]


def kit(words, p7=0):
    assert len(words) == 12
    body, _ = C.dump_a()
    return frame(p7) + words + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("run", kit(RUN)), ("ptst", kit(RUN[:1] + [K.NOP] * 11)), ("run_p7", kit(RUN, 1))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out441"))
