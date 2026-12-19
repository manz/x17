"""Hundred-and-eighteenth round: x16.getb with h[31] = 0, and whether it runs after 1348's jump.

40000016 00040002 e0000000 is x16.getb's shape (783: c0000016 0004000k e00000n0 reads n + 1 stream
bits into A<2k + 1>) with h[31] = 0: a 1-bit read into A<2k + h[31]> = A4?  In a longer program it
sits at q + 7 after 1348's word (jump to q + 0xA, x17 runs only q + 3 and q + 5 in the slots), and
A4 came out 1 at the landing where x17 has 0.  Stream enable as mk75; NAME.stream for sm1run -s.
A4 = 0x300, A5 = 0x310 before.  Slots 0 / 1 = A4, A5 (via R6 / s10).  Read 8 bytes.
  even_ff     the word alone, stream FF..   (A4 1 if it reads into A4)
  even_00     the word alone, stream 00..   (A4 0)
  seq_ff      1348's word, the tst, the x0e (A4 <- 0), this word, nops to the landing; stream FF..
              (A4 1 if this word runs before the landing; 0 if the jump skips it)

    python3 -I mk118.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

GETB0 = [0x40000016, 0x00040002, 0xE0000000]
WORD, TST, X0E = [0xA0200017, 0x60300002, 0x80202004], [0x43A00012, 0x32080010], [0x00A0000E, 0x00041002]


def enable():
    return K.asm("ldi s12, #1", "ldi s14, #4") + [K.NOP, K.NOP, 0xC400000E, 0xE02500C6, K.NOP, K.NOP]


def copy_a(k):
    return [k << 28 | 0x01500017, 0x40000000, 0x400000C0, K.NOP, 0x2D45D9CF, 0x20000202, K.NOP]


def readout():
    return copy_a(4) + K.out_s(10, 0) + copy_a(5) + K.out_s(10, 1)


def kit(seq):
    w = K.seeds() + K.asm(*K.p_all(0)) + enable() + K.asm("lda A4, #0x300", "lda A5, #0x310", "rimm R1, #2") + [K.NOP, K.NOP]
    if not seq:
        return w + GETB0 + [K.NOP, K.NOP, K.NOP] + readout()
    q0 = len(w)
    w += WORD + TST + X0E + GETB0
    w += [K.NOP] * (q0 + 0xA - len(w)) + [K.NOP, K.NOP]
    return w + readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, seq, byte) in enumerate((("even_ff", False, 0xFF), ("even_00", False, 0), ("seq_ff", True, 0xFF)), 1):
            K.write(out, name, kit(seq))
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(bytes([byte]) * 256)
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out118"))
