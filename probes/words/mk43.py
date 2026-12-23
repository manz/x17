"""Forty-third round: two stores that land elsewhere, and a word x17 stops on.

x17 stores s4 at Y:[e1] for 9c85d055 20838c00 (then e1 += 1) and for st.wr 2000008f 20838000
after an lde e1 (4405d006).  On silicon the first store showed one cell above the old e1 and the
second showed nowhere near e1.
Here the window is Y:0x7E0..0x7E7 (seeded 0x5A5A), s4 = 0x11C0, and the stores are aimed into it;
slots 0..7 = Y:0x7E0..0x7E7 after, slot 8 = e1.  Read 18 bytes.
  sta       e1 = 0x7E1, then 9c85d055 20838c00
  stb       lde e1, #0x7e0 (4405d006 with its immediate moved to 1001d008), then st.wr 2000008f 20838000
  stb_k     x17's own `lde e1, #0x7e0` then the st.wr (mk17's stwr, the control)
wa_sJ     060411d0 2c987fc6 (x17 stops on it): mk11's regs files (312 bytes).

    python3 -I mk43.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk11", os.path.join(HERE, "mk11.py"))
M11 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M11)

STA = [0x9C85D055, 0x20838C00]
LDE = (0x4405D006 & ~(0xFFFF << 5)) | 0x7E0 << 5
STWR = [0x2000008F, 0x20838000]
WA = [0x060411D0, 0x2C987FC6]


def file(body):
    w = K.seeds() + K.asm("ldi s9, #0x5a5a")
    for a in range(0x7E0, 0x7E8):
        w += K.store(9, a) + [K.NOP]
    w += K.asm("ldi s4, #0x11c0") + body + [K.NOP, K.NOP]
    w += [0x2D25D9CF, 0x20000004 | 1 << 5, K.NOP] + K.store(9, K.YOUT + 8) + [K.NOP]  # s9 <- e1
    for k, a in enumerate(range(0x7E0, 0x7E8)):
        w += K.asm("lde e15, #%#x" % a) + [K.NOP] + K.asm("ldy s9, e15") + [K.NOP, K.NOP] + K.store(9, K.YOUT + k) + [K.NOP]
    return K.program(w)


def main(out):
    os.makedirs(out, exist_ok=True)
    files = [("sta", K.asm("lde e1, #0x7e1") + [K.NOP, K.NOP] + STA),
             ("stb", [LDE] + STWR), ("stb_k", K.asm("lde e1, #0x7e0") + STWR)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, body in files:
            i += 1
            with open(os.path.join(out, name + ".bin"), "wb") as g:
                g.write(file(body))
            f.write("%d %s one 18\n" % (i, name))
        for j in (0, 1):
            i += 1
            K.write(out, "wa_s%d" % j, M11.regs(WA, j, 0, i))
            f.write("%d wa_s%d one 312\n" % (i, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out43"))
