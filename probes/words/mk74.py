"""Seventy-fourth round: do two words that x17 runs without a store write into Y?

wa  20004017 28002500 00001400 (x17: R4 += 8, s5 <- R4; no store).
wb  80029d76 01200000 803c9400 (x17: nothing).
Each file sets the registers below, presets the eight Y cells 0x14D0..0x14D7 to 0x5A5A, runs the
word (wa: three copies back to back), and reads those eight cells into slots 0..7 (16 bytes).
Variants move one input to show which one names the address or the value.
  wa_dec   e1 0x144F, e2 0x13BC, e5 2, e9 2, R5 0x400, R6 4, R8 0x144F, R10 2, s1 0x480, s4 4, s8 1
  wa_r8    the same with R8 0x1450 (and e1 0x144F kept)
  wa_e1    the same with e1 0x1450 (R8 0x144F kept)
  wa_one   one copy only
  wb_dec   e1 0x10B3, e2 0x13BE, e3 0x14F7, e5 2, R4 0x18, R5 0xC00, R6 4, R8 0x1451, R11 4, R12 4,
             s4 4, s8 1
  wb_e3    e3 0x14F8;  wb_r4  R4 0x19;  wb_s8  s8 2;  wb_r8  R8 0x1452

    python3 -I mk74.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WA = [0x20004017, 0x28002500, 0x00001400]
WB = [0x80029D76, 0x01200000, 0x803C9400]
CELLS = range(0x14D0, 0x14D8)
D386 = {"e1": 0x144F, "e2": 0x13BC, "e5": 2, "e9": 2, "R5": 0x400, "R6": 4, "R8": 0x144F, "R10": 2, "s1": 0x480, "s4": 4, "s8": 1}
D4CD = {"e1": 0x10B3, "e2": 0x13BE, "e3": 0x14F7, "e5": 2, "R4": 0x18, "R5": 0xC00, "R6": 4, "R8": 0x1451, "R11": 4, "R12": 4, "s4": 4, "s8": 1}


def regs(d):
    lines = []
    for k, v in d.items():
        op = {"e": "lde", "R": "rimm", "s": "ldi"}[k[0]]
        lines.append("%s %s, #%#x" % (op, k, v))
    return K.asm(*lines)


def kit(word, d, copies):
    w = K.seeds() + K.asm("ldi s9, #0x5a5a")
    for a in CELLS:
        w += K.store(9, a) + [K.NOP]
    w += K.asm(*K.p_all(0)) + regs(d) + [K.NOP, K.NOP] + word * copies + [K.NOP, K.NOP, K.NOP]
    for k, a in enumerate(CELLS):
        w += K.asm("lde e15, #%#x" % a) + [K.NOP] + K.asm("ldy s9, e15") + [K.NOP, K.NOP] + K.store(9, K.YOUT + k) + [K.NOP]
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [
        ("wa_dec", WA, D386, 3), ("wa_r8", WA, dict(D386, R8=0x1450), 3), ("wa_e1", WA, dict(D386, e1=0x1450), 3),
        ("wa_one", WA, D386, 1), ("wb_dec", WB, D4CD, 1), ("wb_e3", WB, dict(D4CD, e3=0x14F8), 1),
        ("wb_r4", WB, dict(D4CD, R4=0x19), 1), ("wb_s8", WB, dict(D4CD, s8=2), 1), ("wb_r8", WB, dict(D4CD, R8=0x1452), 1),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, word, d, n) in enumerate(files, 1):
            K.write(out, name, kit(word, d, n))
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out74"))
