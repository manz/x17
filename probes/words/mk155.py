"""Hundred-and-fifty-fifth round: 1379's loop from the program's own state, with its set-up word.

In the longer program 00023a97 0086ca00 80030300 (x17: e3 <- #0x11D4, e6 <- 0x2F) runs right before
the loop prologue; silicon then makes 0x30 passes plus a trailing store and leaves e6 = 0xFFFF, while
kits 151 / 153 / 154 (e6 loaded by lde) gave e6_in passes ending at 0.  Here the program's registers
at that word (s2 0x20, s4 4, s5 0x68, s7 1, s8 1; e2 0x282A, e3 0x30, e4 1, e5 0x144E, e9 0x7F; R1 0xE0,
R5 4, R12 1; A4 1, A5 0xE, A6 0x14B0, A7 0x31, A8 1, A12 0x480, A15 1; p2-p6 p8-p10 p12-p14), Y:[0x282A +
k] = 0x100 + k (k = 0..0x3F, through e1).  Slots 0..3 = e2, e3, e6, s1.  Read 16 bytes; host-peek
Y:[0x11D0..0x1210].
  setup_only   the set-up word alone
  full         set-up, prologue, loop body, c0400668, a014a610 4014026f (its slot), nops

    python3 -I mk155.py [OUTDIR]
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

_spec = importlib.util.spec_from_file_location("words_mk151", os.path.join(HERE, "mk151.py"))
M151 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(M151)
SETUP = [0x00023A97, 0x0086CA00, 0x80030300]
SLOT = [0xA014A610, 0x4014026F]
S = {2: 0x20, 4: 4, 5: 0x68, 7: 1, 8: 1}
E = {2: 0x282A, 3: 0x30, 4: 1, 5: 0x144E, 9: 0x7F}
R = {1: 0xE0, 5: 4, 12: 1}
A = {4: 1, 5: 0xE, 6: 0x14B0, 7: 0x31, 8: 1, 12: 0x480, 15: 1}
P = (2, 3, 4, 5, 6, 8, 9, 10, 12, 13, 14)


def kit(full):
    w = K.seeds()
    for k in range(0x40):
        w += K.asm("ldi s9, #%#x" % (0x100 + k)) + K.store(9, 0x282A + k) + [K.NOP]
    lines = ["lde e%d, #%#x" % (k, E.get(k, 0)) for k in range(1, 16)] + ["rimm R%d, #%#x" % (k, R.get(k, 0)) for k in range(1, 16)]
    lines += ["lda A%d, #%#x" % (k, A.get(k, 0)) for k in range(1, 16)] + K.p_all(0) + ["x18.pset p%d" % k for k in P]
    lines += ["ldi s%d, #%#x" % (k, S.get(k, 0)) for k in range(1, 16)]
    w += K.asm(*lines) + [K.NOP, K.NOP] + SETUP
    if full:
        w += M151.BODY + SLOT
    w += [K.NOP] * 6
    c = M151.copy_e
    return w + c(2, 12) + K.out_s(12, 0) + c(3, 12) + K.out_s(12, 1) + c(6, 12) + K.out_s(12, 2) + K.out_s(1, 3)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, full) in enumerate((("setup_only", False), ("full", True)), 1):
            K.write(out, name, kit(full))
            f.write("%d %s one 16\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out155"))
