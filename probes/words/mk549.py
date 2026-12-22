"""Five-hundred-and-forty-ninth round: AAC 0x463's jump with 0x464's jump in its delay slot.

0x463 (4862ac2b) jumps to 0x19C4 on p2 after two delay bundles; 0x464, its first slot, jumps to
0x46D on p2 after one (1325).  Silicon's packet 1 has p2 set at 0x440 and never reaches 0x19C4;
x17 lets the first jump win.  0x463 .. 0x46C at their own q, R1 3 before them:
  at 0x46D: cells 0 / 1 <- R1 (2 if 0x46C ran), cells 2 / 3 <- 0x46D;
  at 0x19C4: its word (R1 <- 1), cells 8 / 9 <- R1, cells 10 / 11 <- 0x19C4.
  none (p all 0), p2 (p2 alone), all (p all 1);
  _j: a nop for 0x464's six syllables (0x463's jump alone); _k: a nop for 0x463 (0x464's alone).
Read 292 bytes; cells 0 .. 11.  Wipe first.

    python3 -I mk549.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk538  # noqa: E402

START, NEAR, FAR = 0x463, 0x46D, 0x19C4
J463 = [0x4862AC2B]
J464 = [0x0D5001C3, 0x00240040, 0x18190000, 0x00000000, 0x00000000, 0x80008030]
W46A = [0x10629574, 0x0B000600]
W46C = [0x0A00004C]
W19C4 = [0x0A00002C]


def mark(slot, v):
    return ([K.NOP] * 3 + K.out_r(1, slot) + K.asm("ldi s9, #%#x" % v) + [K.NOP] + K.out_s(9, slot + 1)
            + mk538.HALT * 8)


def kit(p, a, b):
    w = K.asm(*K.p_all(p == "all"))
    if p == "p2":
        w += K.asm("x18.pset p2")
    w += K.asm("rimm R1, #3", "ldi s3, #0") + [K.NOP] * 2
    w += K.asm("jmp #0x1, #0x0, #%#x" % (START - len(w))) + [K.NOP] * 2
    w = mk538.pad(w, START) + a + b + W46A + W46C
    assert len(w) == NEAR
    return mk538.pad(w + mark(0, NEAR), FAR) + W19C4 + mark(4, FAR)


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [(p, kit(p, J463, J464)) for p in ("none", "p2", "all")]
    rows += [(p + "_j", kit(p, J463, [K.NOP] * 6)) for p in ("p2", "all")]
    rows += [(p + "_k", kit(p, [K.NOP], J464)) for p in ("p2", "all")]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out549"))
