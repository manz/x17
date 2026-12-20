"""Three-hundred-and-fifty-second round: where AAC 0x18D6 (80a00010 a80a0000) goes.

Kit 351 (alone): it left every frame in every p and seed state, landing nowhere the near frame
counts and on the backward frame's fall-through path: a return-like rule.  Here a caller at q
0x100 jumps to the word at q 0x3E00; s9 += 1 on every bundle from 0x103 to 0x3D00, then a jmp
to the out at 0x3F00: s9 = 0x3D00 - landing for a landing in 0x103 .. 0x3D00.  After the word,
two nops and s9 <- -1, out (0xFFFF: it fell through).
  c_M       caller: the kits' jmp with mode M (1 plain, 3 on p1 with p1 set, 4 call), imm 0x3E00
            for mode 4 (its base is OPEN: 0x3E00 - 0x100 relative for the others).
  d_M       the same with a second caller first: q 0xC0 jumps mode M to q 0x100's caller.
Read 4 bytes.  Wipe first.

    python3 -I mk352.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x80A00010, 0xA80A0000]
CALLER, LO, HI, AT, END = 0x100, 0x103, 0x3D00, 0x3E00, 0x3F00
FIRST = 0xC0
SLIDE = K.asm("alu s9, s9, s13, #14")


def jword(mode, q, target):
    imm = target if mode == 4 else (target - q) & 0xFFFF
    p = 1 if mode == 3 else 0
    return 0x4000000B | p << 26 | mode << 21 | imm << 5


def kit(mode, twice):
    w = K.seeds() + K.asm(*K.p_all(0), "x18.pset p1", "ldi s13, #1", "ldi s9, #0") + [K.NOP]
    if twice:
        assert len(w) <= FIRST
        w += [K.NOP] * (FIRST - len(w))
        w += [jword(mode, FIRST, CALLER), K.NOP, K.NOP]
    w += [0x4020000B | ((CALLER - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP] if not twice else []
    assert len(w) <= CALLER
    w += [K.NOP] * (CALLER - len(w)) + [jword(mode, CALLER, AT), K.NOP, K.NOP]
    w += SLIDE * (HI - len(w))
    w += [0x4020000B | ((END - HI) & 0xFFFF) << 5, K.NOP, K.NOP]
    w += [K.NOP] * (AT - len(w)) + WORD + [K.NOP, K.NOP]
    w += K.asm("ldi s9, #-1") + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")
    w += [K.NOP] * (END - len(w))
    return w + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for twice in (False, True):
            for mode in (1, 3, 4):
                i += 1
                name = "%s_%d" % ("d" if twice else "c", mode)
                K.write(out, name, kit(mode, twice))
                f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out352"))
