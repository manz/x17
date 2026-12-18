"""Fifty-first round: does a test read a register its previous bundle just wrote?

In an ALAC decoder on silicon s8 went 1 -> 0 across the bundle before `ptst` 5d5e016d (p7 <- s8
even, 824), and p7 stayed 0, as if the test read the old s8.  Here s8 = 1, p7 = 0, then:
  lat_adj    alu s8, s0, s0, #14 (s8 <- 0), then at once the ptst
  lat_nop    the same with one nop between
  pre_0      s8 = 0 from the start, the ptst (control: expect p7 = 1)
  pre_1      s8 = 1, the ptst (control: expect p7 = 0)
Then the sweep dump (312 bytes): p7 and s8.
w12a_sJ  6d058065 (alu.m s11, s0, s11, #3, #2, #0): does it also write s8?  mk11's regs files.
w174_sJ  e41fb28f 32006800: in a decoder x17 sets p9 here and silicon does not.  mk11's regs files,
         p all 0.

    python3 -I mk51.py [OUTDIR]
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
SW, FL = M11.SW, M11.FL

PTST = [0x5D5E016D]
W12A = [0x6D058065]
W174 = [0xE41FB28F, 0x32006800]


def lat(body, s8, index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + list(FL.seed_set(0))
    w += K.asm("ldi s8, #%d" % s8, "ldi s0, #0") + K.asm(*K.p_all(0)) + [K.NOP, K.NOP]
    return w + body + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    clr = K.asm("alu s8, s0, s0, #14")
    files = [("lat_adj", clr + PTST, 1), ("lat_nop", clr + [K.NOP] + PTST, 1), ("pre_0", PTST, 0), ("pre_1", PTST, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, body, s8 in files:
            i += 1
            K.write(out, name, lat(body, s8, i))
            f.write("%d %s one 312\n" % (i, name))
        for name, word in (("w12a", W12A), ("w174", W174)):
            for j in (0, 1):
                i += 1
                K.write(out, "%s_s%d" % (name, j), M11.regs(word, j, 0, i))
                f.write("%d %s_s%d one 312\n" % (i, name, j))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out51"))
