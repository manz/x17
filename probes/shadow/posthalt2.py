"""posthalt.py's yd tag moved yd, e1 (K.store leaves e1 = 0x7E0) and Y:0x7E0 together, and the
paint's s5 / s11 took 0x77 into their low bytes (0xF77, 0xFCB777; normal 0xD23, 0xFCB740; after
a halt +1).  These files take the three apart and vary yd, set 0 seeds, in n_ (one arm) and h_
(two arms, sm1run -2 0) form as posthalt.py; read 304 bytes.

  e1          e1 <- 0x7E0 only
  mem         Y:0x7E0 <- 0x777, e1 restored to its seed
  e1mem       Y:0x7E0 <- 0x777 and e1 left at 1001d008 (yd untouched)
  yd_VVVV     yd <- VVVV by yld10 from Y:0x7E0, then e1, e14 and s9 restored

    python3 -I posthalt2.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("posthalt", os.path.join(HERE, "posthalt.py"))
PH = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(PH)

ADDR = 0x7E0
E1 = 0x1010
YD = (0x777, 0x001, 0x03F, 0x040, 0x100, 0x7FFF, 0x8000, 0xFFFF, 0x1234)


def mem(v):
    return K.asm("ldi s9, #%d" % (v - 0x10000 if v & 0x8000 else v)) + K.store(9, ADDR) + [K.NOP]


def tag_words(tag, j):
    if not tag:
        return []
    restore = K.asm("lde e1, #%#x" % E1, "ldi s9, #%d" % PH.S9[j])
    if tag == "e1":
        return K.asm("lde e1, #%#x" % ADDR)
    if tag == "mem":
        return mem(0x777) + restore
    if tag == "e1mem":
        return mem(0x777) + K.asm("ldi s9, #%d" % PH.S9[j])
    v = int(tag[3:], 16)
    return (mem(v) + K.asm("lde e14, #%#x" % ADDR, "yld10 s9, e14") + [K.NOP]
            + K.asm("lde e14, #%#x" % PH.E14[j]) + restore)


PH.tag_words = tag_words


def file_list():
    tags = ["e1", "mem", "e1mem"] + ["yd_%04x" % v for v in YD]
    out = []
    for tag in tags:
        out.append(("n_0_%s" % tag, 0, tag, "one"))
        out.append(("h_0_%s" % tag, 0, tag, "two"))
    out += [("n_0", 0, "", "one"), ("h_0", 0, "", "two")]
    return out


PH.file_list = file_list

if __name__ == "__main__":
    PH.main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out_posthalt2"))
