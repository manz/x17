"""Four-hundred-and-forty-third round: 00029dd7 37208000 .. from the route's registers.

ck50: before 00029dd7 37208000 .. all matches; at 20029daf 21438000 silicon has A1 = 0x1494 (x17 0x400) and s9 = e1 =
0x14EE; at 40000005 e1 = 0x2EA3 (x17 0x14ED).  Neither value is in x17's route state.  Every
register here is x17's route value at 00029dd7 37208000 .. (mk441's frame), then the words, then
census.py's _a dump:
  run        00029dd7 37208000 .. to 40000005
  one        00029dd7 37208000 .. alone (then nops)
  e1, e4     run with e1 / e4 + 0x100
  r1, r4     run with R1 / R4 = 0x500
  s1         run with s1 = 0x30
Read 292 bytes.  Wipe first.

    python3 -I mk443.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

S = [0x20, 0x28, 0x0, 0x0, 0x0, 0x0, 0x480, 0x1, 0x0, 0xD00, 0x0, 0x0, 0x0, 0x0, 0x0]
E = [0x14F1, 0x400, 0x13C8, 0x13C8, 0x12A2, 0x12A6, 0x0, 0x8, 0x0, 0x285A, 0x30, 0x3A0, 0x0, 0xFFFF, 0x0]
R = [0x480, 0x0, 0x0, 0x480, 0x1, 0x22BD, 0x3A0, 0x400, 0x30, 0x0, 0x400, 0x0, 0x110, 0x0, 0x0]
A = [0x400, 0x0, 0x31, 0x480, 0x3A0, 0x13C7, 0x1, 0x0, 0x1, 0x0, 0x2, 0x0, 0x0, 0x0, 0x7]
P0 = (7, 9, 14)

RUN = [0x00029DD7, 0x37208000, 0xA0355202, 0x20029DAF, 0x21438000, 0x40400628,
       0x40000005, 0x40000005, 0x40000005]


def frame(s, e, r, a):
    w = K.asm(*K.p_all(1, skip=P0), *["x18.pclr p%d" % k for k in P0])
    lines = []
    for k in range(1, 16):
        if k != 13:
            lines += K.load24(k, s[k - 1])
        lines += ["lde e%d, #%#x" % (k, e[k - 1]), "rimm R%d, #%#x" % (k, r[k - 1]), "lda A%d, #%#x" % (k, a[k - 1])]
    return w + K.asm(*lines, "ldi s13, #0") + [K.NOP]


def kit(words, s=S, e=E, r=R, a=A):
    body, _ = C.dump_a()
    return frame(s, e, r, a) + words + body + K.asm("x17.halt") * 0x200


def bump(v, i, x):
    v = list(v)
    v[i] = x
    return v


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [
        ("run", kit(RUN)),
        ("one", kit(RUN[:3] + [K.NOP] * 6)),
        ("e1", kit(RUN, e=bump(E, 0, 0x15F1))),
        ("e4", kit(RUN, e=bump(E, 3, 0x14C8))),
        ("r1", kit(RUN, r=bump(R, 0, 0x500))),
        ("r4", kit(RUN, r=bump(R, 3, 0x500))),
        ("s1", kit(RUN, s=bump(S, 0, 0x30))),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out443"))
