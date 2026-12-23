"""Hundred-and-second round: what counts 1336's loop?

1336: 9c034359 00080595 52000110 0000002c loops q + 4 .. q + 0x1C; in kits 101 / 101b it never
finished.  Where it ran in a longer program the body ran once and execution went on past it, with
R8 = 0 there.  w1[19:16] = 8: candidate count R8, e8 or s8 (the seeds hold 0x3008 / 0x1080 /
01764c02 00000118 .., which would run past a kit's time).  Body: s3 += s4 (s4 = 1, s3 = 0), then nops to
q + 0x1B; after it the result store.  Slot 0 = s3 = the number of passes (8 bytes: slot 0, then
slot 1 = 0x456 when the run got past the loop).
  r8_0, r8_3, e8_3, s8_3, all_3 (R8 = e8 = s8 = 3)

    python3 -I mk102.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

LOOP = [0x9C034359, 0x00080595, 0x52000110, 0x0000002C]
CASES = (("r8_0", ["rimm R8, #0"]), ("r8_3", ["rimm R8, #3"]), ("e8_3", ["lde e8, #3"]), ("s8_3", ["ldi s8, #3"]),
         ("all_3", ["rimm R8, #3", "lde e8, #3", "ldi s8, #3"]))


def kit(pre):
    w = K.seeds() + K.asm(*K.p_all(0)) + K.asm("ldi s3, #0", "ldi s4, #1", "ldi s5, #0x456", *pre) + [K.NOP, K.NOP]
    body = K.asm("alu s3, s3, s4, #14")
    body += [K.NOP] * (0x18 - len(body))
    w += LOOP + body + [K.NOP, K.NOP]
    return w + K.out_s(3, 0) + K.out_s(5, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, pre) in enumerate(CASES, 1):
            K.write(out, name, kit(pre))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out102"))
