"""Four-hundred-and-forty-ninth round: 017519c0 00000088 .. and 00000003 0bb80000 .. from the route's registers.

ck52: at 017519c0 00000088 ..'s arrival silicon has p3 = 1, as x17; ck53: silicon never takes 00000003 0bb80000 ..'s jump,
which kit 448 shows is on p3 (falling through it sets p3).  So 017519c0 00000088 .. (x01 017519c0 00000088
0180c0c0 00000000 5511e020 07000038 0000f004) may clear p3 from the route's values.  Every
register is x17's route value at 017519c0 00000088 .. (mk443's frame), then the words, then census.py's _a dump:
  one        017519c0 00000088 .. alone
  both       017519c0 00000088 .., 00000003 0bb80000 ..
  r5         one with R5 = 0
  s15        one with s15 = 0
  e1         one with e1 = 0x2E9D
Read 292 bytes.  Wipe first.

    python3 -I mk449.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import census as C  # noqa: E402
import kitlib as K  # noqa: E402
import mk443  # noqa: E402

S = [0x20, 0x28, 0x0, 0x0, 0x0, 0x0, 0x480, 0x1, 0x0, 0xD00, 0x0, 0x0, 0x0, 0x0, 0x11C3]
E = [0x2E8D, 0x400, 0x13C8, 0x14F0, 0x12A2, 0x12A6, 0x0, 0x8, 0x0, 0x285A, 0x30, 0x3A0, 0x0, 0xFFFF, 0x0]
R = [0x480, 0x0, 0x0, 0x480, 0x1, 0x22BD, 0x3A0, 0x400, 0x30, 0x0, 0x400, 0x0, 0x110, 0x0, 0x0]
A = [0x0, 0x0, 0x31, 0x480, 0x3A0, 0x13C7, 0x1, 0x0, 0x1, 0x0, 0x2, 0x0, 0x0, 0x0, 0x7]

C43 = [0x017519C0, 0x00000088, 0x0180C0C0, 0x00000000, 0x5511E020, 0x07000038, 0x0000F004]
C4A = [0x00000003, 0x0BB80000, 0x1F806000, 0x08000001, 0x000EC000, 0x0020FF00]


def kit(words, s=S, e=E, r=R):
    mk443.P0 = (4, 5, 7, 9, 14)
    body, _ = C.dump_a()
    return mk443.frame(s, e, r, A) + words + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [
        ("one", kit(C43)),
        ("both", kit(C43 + C4A)),
        ("r5", kit(C43, r=mk443.bump(R, 4, 0))),
        ("s15", kit(C43, s=mk443.bump(S, 14, 0))),
        ("e1", kit(C43, e=mk443.bump(E, 0, 0x2E9D))),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out449"))
