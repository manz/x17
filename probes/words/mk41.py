"""Forty-first round: an e9 load, an ALAC x02, and a repeat from a decoder's full state.

w36a_sJ  80000076 13000004 92000005: in a decoder on silicon e9 0 -> 3 where x17 changes nothing.
w262_sJ  2d0001c3 000001c8 0640c000 50000000 0000c820 a1702810 (an ALAC decoder stops on it).
         mk11's regs files (312 bytes).
w381_full  28200017 60012d50 61fcb804 from a decoder's full register state on silicon: s1 0x480,
         s4 4, s8 1; e1 0x3E00, e2 0x13BC, e5 2, e9 2; A1 0x1483, A4 0xCFF, A11 0x149F, A15 0x14A2;
         R6 4, R8 0x144E, R10 2; p0/p7/p10/p12/p13 set; everything else 0.  There it ran on with
         s1 0xC80, s3 2, R5 0xC00, R10 0, p10 0.  The word, two nops, the sweep dump (312 bytes).

    python3 -I mk41.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk39", os.path.join(HERE, "mk39.py"))
M39 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M39)
M11, SW, FL = M39.M11, M39.SW, M39.FL

W36A = [0x80000076, 0x13000004, 0x92000005]
W262 = [0x2D0001C3, 0x000001C8, 0x0640C000, 0x50000000, 0x0000C820, 0xA1702810]


def full(index):
    w = SW.mark(SW.INDEX, index) + SW.mark(SW.MARK, 0xBAD) + M39.zeros()
    w += K.asm("ldi s1, #0x480", "ldi s4, #4", "ldi s8, #1")
    w += K.asm("lde e2, #0x13bc", "lde e5, #2", "lde e9, #2")
    w += K.asm("lda A1, #0x1483", "lda A4, #0xcff", "lda A11, #0x149f", "lda A15, #0x14a2")
    w += K.asm("rimm R6, #4", "rimm R8, #0x144e", "rimm R10, #2", "lde e1, #0x3e00")
    w += K.asm(*["x18.pset p%d" % k if k in M39.LIVE else "x18.pclr p%d" % k for k in range(1, 16)]) + [K.NOP, K.NOP]
    return w + M39.W381 + [K.NOP, K.NOP] + list(FL.dump())


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for name, word in (("w36a", W36A), ("w262", W262)):
            for j in (0, 1):
                i += 1
                K.write(out, "%s_s%d" % (name, j), M11.regs(word, j, 0, i))
                f.write("%d %s_s%d one 312\n" % (i, name, j))
        i += 1
        K.write(out, "w381_full", full(i))
        f.write("%d w381_full one 312\n" % i)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out41"))
