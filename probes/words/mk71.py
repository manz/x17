"""Seventy-first round: an AAC decoder's init st.wr chain.

Init q 0x12..0x1E: lde e1, #0x108F, then st.wr words that store into Y:[e1] and move e1 on
(e1 0x108F -> 0x1090 -> 1 -> 3 -> 4 -> 2), with ldi s1, #0x10 / #0x800 between.  Silicon ends
with Y1 = 2 and Y3 = 0; x17 stores s1 = 0 at both.  The chain runs once from mk46's latency
frame (seeds, Y:0..7 and Y:0x108F / 0x1090 preset to 0x5A5A), with s1 = 0x777 or 0, and
reads those ten Y cells back into slots 0..9 (20 bytes).  The stopx at q 0x1F is left out.

    python3 -I mk71.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

CHAIN = [0x440211E6, 0x2002120F, 0x20438000, 0x2000002F, 0x20438000, 0x2000006F, 0x20238000,
         0x2000008F, 0x20438000, 0xCA20020B, 0x2000004F, 0x20238000, 0xCA21000B]
CELLS = list(range(0, 8)) + [0x108F, 0x1090]


def chain(s1):
    w = K.seeds() + K.asm("ldi s9, #0x5a5a")
    for a in CELLS:
        w += K.store(9, a) + [K.NOP]
    w += K.asm("ldi s1, #%#x" % s1) + [K.NOP, K.NOP] + CHAIN + [K.NOP, K.NOP]
    for k, a in enumerate(CELLS):
        w += K.asm("lde e15, #%#x" % a) + [K.NOP] + K.asm("ldy s9, e15") + [K.NOP, K.NOP] + K.store(9, K.YOUT + k) + [K.NOP]
    return K.program(w)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, s1 in enumerate((0x777, 0), 1):
            K.write(out, "chain_s1_%x" % s1, chain(s1))
            f.write("%d chain_s1_%x one 20\n" % (i, s1))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out71"))
