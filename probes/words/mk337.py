"""Three-hundred-and-thirty-seventh round: which p 10808017 20000000 .. and 00000017 96330060 .. test, and where they go.

Kit 336: 10808017 20000000 417e4611 does A1 <- A1 + R8 with p all clear and jumps with
p all set; 00000017 96330060 41794408 jumps with p all clear and does e3 (and s3) <-
e3 + R4 with p all set.
  oK_Q      census.py's _a frame, gen.py seeds, p all 0 but pK (K 1 .. 15).
  xK_Q      the same, p all 1 but pK.
  t_Q       mk332's slide frame (word at q 0x400, s9 += 1 from q a run of words .., out s9 =
            00000017 96330060 .. - target, 0xFFFF on fall-through), p all on its jumping side.
Runner: wipe the result block first (0xEE).  o / x: 73 slots, read 292 bytes; t: read 4 bytes.

    python3 -I mk337.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import census as C  # noqa: E402
import kitlib as K  # noqa: E402

WORDS = {0x1080801720000000: ([0x10808017, 0x20000000, 0x417E4611], 1), 0x0000001796330060: ([0x00000017, 0x96330060, 0x41794408], 0)}
AT, SLIDE, END = 0x400, 0x500, 0x500 + 2470


def frame(word, preset):
    w = K.seeds() + K.asm(*K.p_all(preset[0]))
    w += K.asm(*(("x18.pclr p%d" if preset[0] else "x18.pset p%d") % k for k in preset[1]))
    body, slots = C.dump_a()
    return w + [K.NOP] + word + [K.NOP] * 3 + body + K.asm("x17.halt") * 0x200, slots


def slide(word, p):
    w = K.seeds() + K.asm(*K.p_all(p)) + K.asm("ldi s13, #1", "ldi s9, #0") + [K.NOP]
    w += [0x4020000B | ((AT - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    w += [K.NOP] * (AT - len(w)) + word + [K.NOP] * 6
    w += K.asm("ldi s9, #-1") + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")
    w += [K.NOP] * (SLIDE - len(w)) + K.asm("alu s9, s9, s13, #14") * (END - SLIDE)
    return w + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, (word, jump_p) in WORDS.items():
            for k in range(1, 16):
                for tag, preset in (("o", (0, (k,))), ("x", (1, (k,)))):
                    i += 1
                    name = "%s%d_%x" % (tag, k, q)
                    words, slots = frame(word, preset)
                    K.write(out, name, words)
                    f.write("%d %s one %d\n" % (i, name, 4 * slots))
            i += 1
            K.write(out, "t_%x" % q, slide(word, jump_p))
            f.write("%d t_%x one 4\n" % (i, q))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out337"))
