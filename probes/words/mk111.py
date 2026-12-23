"""Hundred-and-eleventh round: the A write of a class-011 pair with #h[20:5] = 0.

20200010 60449000 (0x10, S class 011, S[6:3] = 0, h[29:25] = 16): x17 (1307) loads
s<h[24:21]> = s1 <- X:[A16] and A16 <- #h[20:5] = 0.  In a longer program A16 held 00000002 2000a118 .. before
it, and a later X:[A16] load read X:[0x14AA] (4) on silicon, not X:[0] (0): A16 - 1, not #0?
A16 is read back through that later load, 440295f6 70178008 00000108 (s7 <- X:[A<xi = 16>]).
X cells (through A20): 0x0 0x333, 0x50 0x555, 0xFF c1000034 3200016a, 0x100 0x111, 0x101 0x444.
Each file: seeds, p all 0, A16 = 0x100; the pair; nops; the load; slots 0 / 1 = s7, s1 (8 bytes).
  imm0    20200010 60449000 as found   (s7: c1000034 3200016a = A16 - 1; 0x333 = #0; 0x111 = held)
  imm50   20200a10 60449000 (# = 0x50)  (0x555 = #; c1000034 3200016a = A16 - 1)
s1 = X:[0x100] = 0x111 in both if the pair's load reads the old A16.

    python3 -I mk111.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

LOAD = [0x440295F6, 0x70178008, 0x00000108]
CELLS = {0x0: 0x333, 0x50: 0x555, 0xFF: 0x222, 0x100: 0x111, 0x101: 0x444}
CASES = (("imm0", 0x20200010), ("imm50", 0x20200010 | 0x50 << 5))


def kit(head):
    w = K.seeds() + K.asm(*K.p_all(0))
    for a, v in CELLS.items():
        w += K.asm("lda A20, #%#x" % a, "ldi s9, #%#x" % v, "stx A20, s9") + [K.NOP]
    w += K.asm("lda A16, #0x100", "ldi s7, #0", "ldi s1, #0") + [K.NOP, K.NOP]
    w += [head, 0x60449000, K.NOP, K.NOP, K.NOP] + LOAD + [K.NOP, K.NOP, K.NOP]
    return w + K.out_s(7, 0) + K.out_s(1, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, head) in enumerate(CASES, 1):
            K.write(out, name, kit(head))
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out111"))
