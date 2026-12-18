"""Hundred-and-thirteenth round: 1343's A16, taken and not taken, read through an X load.

Kit 112: with p all 0 (44029556 0a100058 0000be00 falls through) a marker stored through A16
afterwards landed nowhere in X:0..0x1BFF and not at A16's old 0x300.  In the longer program p10
was set (the jump taken: q + 0x5F after two delay slots) and the store landed at 0x14AA.
Here A16 is read with x16's X load 440295f6 70178008 00000108 (s7 <- X:[A16]) instead.
X cells (through A20): 0x300 = 0x333, 0x14AA = 0x5555.  A16 = 0x300 before the word.
  nt   p all 0 (falls through): load + store s7 to Y:0x700 on the fall-through path
  tk   p10 = 1 (taken): the same at the landing q + 0x5F, into Y:0x701
Both files carry both paths (the other slot stays 0).  Read 4 bytes (two halfwords).
s7 0x5555: A16 = 0x14AA; 0x333: A16 held; 0: somewhere unseeded.

    python3 -I mk113.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0x44029556, 0x0A100058, 0x0000BE00]
LOAD = [0x440295F6, 0x70178008, 0x00000108]
CELLS = {0x300: 0x333, 0x14AA: 0x5555}


def path(slot):
    return LOAD + [K.NOP, K.NOP, K.NOP] + K.store(7, K.YOUT + slot) + [K.NOP] + K.asm("x17.halt") + [K.NOP, K.NOP]


def kit(taken):
    w = K.seeds() + K.asm(*K.p_all(0))
    for a, v in CELLS.items():
        w += K.asm("lda A20, #%#x" % a, "ldi s9, #%#x" % v, "stx A20, s9") + [K.NOP]
    w += K.asm("lda A16, #0x300", "ldi s7, #0", *(["x18.pset p10"] if taken else [])) + [K.NOP, K.NOP]
    q0 = len(w)
    w += WORD + [K.NOP, K.NOP] + path(0)
    land = q0 + 0x5F
    assert len(w) <= land, (len(w), land)
    w += [K.NOP] * (land - len(w)) + path(1)
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, taken) in enumerate((("nt", False), ("tk", True)), 1):
            K.write(out, name, kit(taken))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out113"))
