"""Four-hundred-and-twenty-ninth round: a run of words from the route's registers.

ck38 matched x17 at 42ed6047's arrival; at 10a00012 ae902006's (ck40, the first delay slot of 00007ff6 01180032 ..'s
jump) silicon has A12 = 1, x17 0.  Kit 428 ran 42ed6047 and 00007ff6 01180032 .. from seeds: no A12 write.  Here
every register is x17's route value at 42ed6047 (A12 = 0), census.py's _a frame:
  seq        42ed6047, 40000005 (nop), 00007ff6 01180032 .., then the dump (00007ff6 01180032 ..'s jump is on p? if taken, the
             delay slots are the dump's first words)
  c4         42ed6047 alone
  c6         00007ff6 01180032 .. alone (registers as after 42ed6047: R11 = 0x400)
Read 292 bytes.  Wipe first.

    python3 -I mk429.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

S = [8, 0x30, 0, 4, 0, 0, 0x480, 1, 0, 0, 0, 0, 0, 0, 0]
E = [0x10A2, 0x400, 0x13C8, 0, 0x12A2, 0x12A6, 0, 0, 0, 0x285A, 0x30, 0x3A0, 0, 0xFFFF, 0]
R = [0, 1, 0x13BC, 0x480, 1, 0, 0x3A0, 0x400, 0x30, 0, 0, 0, 0x110, 0, 0]
A = [0x400, 0, 0x31, 0x480, 0x3A0, 0x13C7, 1, 0x480, 1, 0, 2, 0, 0, 0, 7]
P0 = (7, 9, 14)

C4 = [0x42ED6047]
C6 = [0x00007FF6, 0x01180032, 0x80002400]


def frame(r11=0):
    r = list(R)
    r[10] = r11
    w = K.asm(*K.p_all(1, skip=P0), *["x18.pclr p%d" % k for k in P0])
    lines = []
    for k in range(1, 16):
        if k != 13:
            lines += K.load24(k, S[k - 1])
        lines += ["lde e%d, #%#x" % (k, E[k - 1]), "rimm R%d, #%#x" % (k, r[k - 1]),
                  "lda A%d, #%#x" % (k, A[k - 1])]
    return w + K.asm(*lines, "ldi s13, #0") + [K.NOP]


def kit(words, r11=0):
    body, _ = C.dump_a()
    return frame(r11) + words + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("seq", kit(C4 + [K.NOP] + C6)), ("c4", kit(C4)), ("c6", kit(C6, 0x400))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out429"))
