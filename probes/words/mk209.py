"""Two-hundred-and-ninth round: the 406cc0a7 loop's straight-line body up to 14012808, in one frame.

fp23: the program's 549a096d ptst p5 (549a096d) gives p5 0; kits 205 - 208 (ldi / ptst / br alone,
landed on by a jump, s at the program's values, s0 loaded) all give p5 1.  Here the frame runs the
program's own words a run of words (e11 <- e6, lde e15, rop R1, the a2000010 be07636d bcc (1414: no jump),
ldy.r s0, rop s3, ptst p2), then 486196eb's jmp mode 3 on p2 re-aimed 0x20 ahead with its slots
9c05d935 24000506 / 40003ba9, landing on ldi s1 #0x64; ptst; br p5 +0x25.  The fall-through sets s12 2 and the
br target s12 3; then kit 177's readout (s12 slot 11, p5 slot 58).  Read 276 bytes.  State
before 0xAA1 as the program's at pass 1 (x17, matching fp18 / fp24 / fp25 where measured): s
all 0 but s4 4, s7 0x1F, s8 1; e5 0, e6 0x31, e8 0x64, e13 0x13CE; R1 4, R6 0; p prog.
  body       a run of words, the jump, ldi / ptst / br
  from_aa7   a run of words only
  from_aa9   the jump and its slots only (kit 206's m3_slots, program state)

    python3 -I mk209.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk175 import jmp17  # noqa: E402
from mk177 import readout  # noqa: E402

LDI, PTST, BR = 0xF2200C8B, 0x549A096D, 0x14012808
BODY = [0x402016C7, 0x7C0279C6, 0x406CC0A7, 0xA2000010, 0xBE07636D, 0x404003AA, 0x4C2E2107, 0x491B816D]
SLOTS = [0x9C05D935, 0x24000506, 0x40003BA9]
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)
OUT = 0x180
AHEAD = 0x20
STATE = ["ldi s%d, #0" % k for k in (1, 2, 3, 5, 6, 9, 10, 11, 13, 14, 15)] + [
    "ldi s4, #4", "ldi s7, #0x1f", "ldi s8, #1", "lde e5, #0", "lde e6, #0x31", "lde e8, #0x64",
    "lde e13, #0x13ce", "rimm R1, #4", "rimm R6, #0"]


def frame(body):
    w = K.seeds() + K.asm(*STATE, "ldi s12, #0", *mk180.p_lines(0, PROG_P)) + [K.NOP, K.NOP]
    w += body
    w += [0x4000000B | 2 << 26 | 3 << 21 | AHEAD << 5] + SLOTS
    land = len(w) - 1 - len(SLOTS) + AHEAD
    w += [K.NOP] * (land - len(w)) + [LDI, PTST, BR]
    br = len(w) - 1
    w += [K.NOP, K.NOP] + K.asm("ldi s12, #2")
    w += jmp17(OUT - len(w))
    w += [K.NOP] * (br + 0x25 - len(w)) + K.asm("ldi s12, #3")
    w += jmp17(OUT - len(w))
    assert len(w) <= OUT
    return w + [K.NOP] * (OUT - len(w)) + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("body", frame(BODY)), ("from_aa7", frame(BODY[6:])), ("from_aa9", frame([])))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out209"))
