"""Hundred-and-sixteenth round: where does 1326's "+ 3" come from?

1326: a0200017 60300002 80202004 (an x17 that always jumps q + 0xA) wrote s1 <- R1 + 3 in its
measured runs (R1 = 0 / 0x11 / 0x30).  In a longer program, with R1 = 2, it wrote s1 = 2.  So the
+ 3 is state the kits had and that program did not.  Candidate: 649's A0 latch / the previous
bundle's result (1326 says A0 reads this word's result afterwards).  R1 = 0x100 in each file; the
word comes right after the bundle named; its jump lands on q + 0xA (nops between); slot 0 = s1.
  prev_ldi3    ldi s2, #3 just before       (0x103 if s1 <- R1 + the previous result)
  prev_ldi40   ldi s2, #0x40 just before    (0x140)
  prev_nop     a nop just before            (0x100)
  zeroed       nop before; s1..s15, e1..e15, R2..R15 = 0 (only R1 set)
Read 4 bytes.
Also 00a0000e 00041002's x0e 00a0000e 00041002 (1309: A<2 * S[3:0]> = A4 <- #h[20:5] = 0), which left A4 = 1
in that program.  A4 = 0x300 before; slot 0 = A4 (via R6 / s10).
  a4_imm0      as found
  a4_imm41d    head 00a083ae (# = 0x41D, 1309's measured value)

    python3 -I mk116.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

WORD = [0xA0200017, 0x60300002, 0x80202004]
CASES = (("prev_ldi3", ["ldi s2, #3"], False), ("prev_ldi40", ["ldi s2, #0x40"], False), ("prev_nop", [], False),
         ("zeroed", [], True))


def kit(prev, zeroed):
    w = K.seeds() + K.asm(*K.p_all(0))
    if zeroed:
        w += K.asm(*["ldi s%d, #0" % k for k in range(1, 16)], *["lde e%d, #0" % k for k in range(1, 16)],
                   *["rimm R%d, #0" % k for k in range(2, 16)])
    w += K.asm("rimm R1, #0x100") + [K.NOP, K.NOP]
    w += (K.asm(*prev) if prev else [K.NOP])
    q0 = len(w)
    w += WORD
    w += [K.NOP] * (q0 + 0xA - len(w)) + [K.NOP, K.NOP]
    return w + K.out_s(1, 0)


X0E = [0x00A0000E, 0x00041002]


def copy_a(k):
    return [k << 28 | 0x01500017, 0x40000000, 0x400000C0, K.NOP, 0x2D45D9CF, 0x20000202, K.NOP]


def kit_a4(head):
    w = K.seeds() + K.asm(*K.p_all(0), "lda A4, #0x300") + [K.NOP, K.NOP]
    return w + [head, X0E[1], K.NOP, K.NOP, K.NOP] + copy_a(4) + K.out_s(10, 0)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, prev, zeroed) in enumerate(CASES, 1):
            K.write(out, name, kit(prev, zeroed))
            f.write("%d %s one 4\n" % (i, name))
        for j, (name, head) in enumerate((("a4_imm0", 0x00A0000E), ("a4_imm41d", 0x00A0000E | 0x41D << 5)), len(CASES) + 1):
            K.write(out, name, kit_a4(head))
            f.write("%d %s one 4\n" % (j, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out116"))
