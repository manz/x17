"""Three-hundred-and-thirty-second round: does a a run of words jump?

Silicon, packet 0: both arrivals pass 882151c1 00000541 .. (p3 0, p7 0, p8 1), and in that state the block
9c029c95 30004219 .. 410002aa falls through 0c01b808 (kit 331); yet 58027926 is reached once and after 402ae407.  Kit
331's markers could not tell a jump out of a4000010 aa46000c / 410002aa (0c01b808's slots) landing in its nop
runs.  Here each word runs alone at q 0x400 in mk327's frame: a slide of s9 += 1 from q 0x500
to 00000017 96330060 .., s9 = 0 before, so the out at 00000017 96330060 .. gives 0xEA6 - target; a fall-through writes
0xFFFF.
  w_Q_P     word Q alone, p1 .. p15 all P (0 or 1).
Out s9 (slot 0).  Read 4 bytes.

    python3 -I mk332.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORDS = {
    0xA4000010AA46000C: [0xA4000010, 0xAA46000C],
    0x410002AA: [0x410002AA],
    0x58027926: [0x58027926],
    0x48027906: [0x48027906],
    0x40002AC9: [0x40002AC9],
}
AT, SLIDE, END = 0x400, 0x500, 0xEA6


def kit(q, p):
    w = K.seeds() + K.asm(*K.p_all(p)) + K.asm("ldi s13, #1", "ldi s9, #0") + [K.NOP]
    w += [0x4020000B | ((AT - len(w)) & 0xFFFF) << 5, K.NOP, K.NOP]
    w += [K.NOP] * (AT - len(w)) + WORDS[q] + [K.NOP] * 6
    w += K.asm("ldi s9, #-1") + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")
    assert len(w) <= SLIDE
    w += [K.NOP] * (SLIDE - len(w)) + K.asm("alu s9, s9, s13, #14") * (END - SLIDE)
    return w + [K.NOP] + K.out_s(9, 0) + K.asm("x17.halt")


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q in WORDS:
            for p in (0, 1):
                i += 1
                name = "w_%x_%d" % (q, p)
                K.write(out, name, kit(q, p))
                f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out332"))
