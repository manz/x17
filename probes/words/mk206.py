"""Two-hundred-and-sixth round: f2200c8b .. 14012808 (ldi s1 #0x64; ptst p5; br p5 +0x25) landed on by a jump.

fp21: in the program 14012808's br falls through (one arrival a pass, the fall-through's s1 <- 0),
while kit 205 ran the same three words straight-line and the br was taken.  In the program
f2200c8b is the landing of 486196eb's jmp mode 3 on p2 (486196eb), whose slots are 9c05d935 24000506
(9c05d935 24000506: p2 <- 1, e13) and 40003ba9 (40003ba9, dld e13).  Each file: seeds, p prog
(p0..p4, p6, p8, p10, p12..p14), a jump 0x20 ahead, its two slots, the three words at the
landing; the fall-through sets s12 2 and the br target s12 3; then kit 177's 69-slot readout
(s12 slot 11, s1 slot 1, p5 slot 58).  Read 276 bytes.
  m3_nops     jmp mode 3 on p2, two nop slots
  m3_slots    jmp mode 3 on p2, slots 9c05d935 24000506 and 40003ba9
  m1_nops     jmp mode 1 (always), two nop slots

    python3 -I mk206.py [OUTDIR]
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
SLOTS = [0x9C05D935, 0x24000506, 0x40003BA9]
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)
OUT = 0x100
AHEAD = 0x20


def frame(mode, slots):
    w = K.seeds() + K.asm("ldi s12, #0", *mk180.p_lines(0, PROG_P)) + [K.NOP, K.NOP]
    w += [0x4000000B | 2 << 26 | mode << 21 | AHEAD << 5] + slots
    land = len(w) - 1 - len(slots) + AHEAD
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
    files = (
        ("m3_nops", frame(3, [K.NOP, K.NOP])),
        ("m3_slots", frame(3, SLOTS)),
        ("m1_nops", frame(1, [K.NOP, K.NOP])),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out206"))
