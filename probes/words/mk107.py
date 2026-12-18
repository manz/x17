"""Hundred-and-seventh round: where does the bundle after 1336's word load s9 from?

Kit 106: 1336's word alone does s5 += s9 and p10 <- 1 and leaves s9 and (A11-relative cells)
alone; with d72278f0 61648002 behind it s9 ends X:[0x19C2] = 0x5000 = X:[A11 - 0x2C] (w4 = 0x2C)
where x17 (and the bundle without the word) loads X:[A11] = 0x6015.  State as kit 106.
  with_33a_a11   the word, d72278f0 61648002; A11 = 0x19F0 (X:[0x19C4] = 0x4444).  Y:0x700 = s9.
  alone_A        the word alone; Y:0x700 = A11 (via R6 / s10).
  with_33a_A     the word, d72278f0 61648002; Y:0x700 = A11.
  plain_A        d72278f0 61648002 alone (no word); Y:0x700 = A11, Y:0x701 = s9 (control:
                 x17 has A11 <- 0x13C7, s9 <- 0x6015).
Read 4 bytes.

    python3 -I mk107.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk106", os.path.join(HERE, "mk106.py"))
M106 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M106)
W336, W33A, XCELLS = M106.W336, M106.W33A, M106.XCELLS


def copy_a(k):
    """R6 <- A_k, s10 <- R6 (out_a's copy)."""
    return [k << 28 | 0x01500017, 0x40000000, 0x400000C0, K.NOP, 0x2D45D9CF, 0x20000202, K.NOP]


def kit(a11, word, extra, tail):
    w = K.seeds() + K.asm(*K.p_all(0))
    for a, v in XCELLS.items():
        w += K.asm("lda A20, #%#x" % a, *K.load24(9, v), "stx A20, s9") + [K.NOP]
    w += K.asm(*K.load24(5, 0x263DD), *K.load24(9, 0x6015), "lda A11, #%#x" % a11, "lde e1, #0x80")
    w += [K.NOP, K.NOP]
    body = extra + tail
    assert len(body) + 4 <= 0x1C, len(body)
    return w + (W336 if word else []) + body + [K.NOP] * 8 + K.asm("x17.halt")


CASES = (("with_33a_a11", 0x19F0, True, W33A, K.store(9, K.YOUT)),
         ("alone_A", 0x19EE, True, [], copy_a(11) + K.store(10, K.YOUT)),
         ("with_33a_A", 0x19EE, True, W33A, copy_a(11) + K.store(10, K.YOUT)),
         ("plain_A", 0x19EE, False, W33A, K.store(9, K.YOUT + 1) + copy_a(11) + K.store(10, K.YOUT)))


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, a11, word, extra, tail) in enumerate(CASES, 1):
            K.write(out, name, kit(a11, word, extra, tail))
            f.write("%d %s one 4\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out107"))
