"""Three-hundred-and-eighty-first round: does e0f42670 42160030's ystm read Y:[e3] or the yd latch?

ck15: on silicon e0f42670 42160030's e0f42670 42160030 (ystm, S[17:16] = 10, fn 10) leaves R1 = A7 = 0x480, the
word 31166670 46160000 read last, where x17 reads Y:[e3 = 0x13C2] = 0.  Here Y:[e3] and a second cell get two
different patterns, and a plain load (40c0026a's ldy.r, R3 <- Y:[e3'], e3' the second cell's e4) runs
before the word or not, so yd holds the second pattern or whatever the frame left.  gen.py seeds
(e3 0x1030, e4 0x1040), census.py's _a frame, p all 0.
  c13_L_Y   L 1: the ldy.r of Y:[e4] first, 0 not; Y 1: Y:[0x1030] <- 0x1130, Y:[0x1040] <- 0x2240,
            2: 0x0C30 / 0x0D40.
Read 292 bytes.  Wipe first.

    python3 -I mk381.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORD = [0xE0F42670, 0x42160030]
LDY_E4 = 0x40C0028A  # ldy.r s0, e4, R3


def kit(load, y):
    va, vb = (0x1130, 0x2240) if y == 1 else (0x0C30, 0x0D40)
    w = K.asm("ldi s2, #%d" % va) + [K.NOP] + K.store(2, 0x1030) + [K.NOP]
    w += K.asm("ldi s2, #%d" % vb) + [K.NOP] + K.store(2, 0x1040) + [K.NOP]
    w += C.seeds(False) + K.asm(*K.p_all(0)) + [K.NOP]
    if load:
        w += [LDY_E4, K.NOP]
    w += WORD + [K.NOP] * 3
    body, _ = C.dump_a()
    return w + body + K.asm("x17.halt") * 0x200


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for load in (0, 1):
            for y in (1, 2):
                i += 1
                name = "e0f4267042160030_%d_%d" % (load, y)
                K.write(out, name, kit(load, y))
                f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out381"))
