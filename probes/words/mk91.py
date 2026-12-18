"""Ninety-first round: which words before the first getb move the stream position?

Each file enables the stream (ldi s12, #1; ldi s14, #4; ld0e.sen c400000e e02500c6), runs the
words under test, then x16.getb of 8 bits into A15 and 8 more into A13 (MSB-first, kit 75's
control read 0x12, 0x34 from this stream).  Slots 0 / 1 = A15, A13; a word that consumed n bits
shifts both reads by n.  12 34 56 78 9A BC DE F0 repeated, as NAME.stream for sm1run -s.  8 bytes.
  ctl        nothing between (expect 0x12, 0x34)
  ld0e_own   ld0e s0, #0x100, #2 (9c00200e 00040004)
  ld0e_x2    the same twice
  ld0e_a     9c03384e 50040595
  ld0e_b     c4032b0e 00248035
  x16_a      c40289d6 13004000 8000000c
  x16_b      44029556 0a100058 0000be00
  x16_c      440295f6 70178008 00000108

    python3 -I mk91.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

PATTERN = bytes([0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0]) * 32
LD0E_OWN = [0x9C00200E, 0x00040004]
WORDS = {
    "ctl": [],
    "ld0e_own": LD0E_OWN,
    "ld0e_x2": LD0E_OWN + [K.NOP] + LD0E_OWN,
    "ld0e_a": [0x9C03384E, 0x50040595],
    "ld0e_b": [0xC4032B0E, 0x00248035],
    "x16_a": [0xC40289D6, 0x13004000, 0x8000000C],
    "x16_b": [0x44029556, 0x0A100058, 0x0000BE00],
    "x16_c": [0x440295F6, 0x70178008, 0x00000108],
}


def getb(a_odd, bits):
    return [0xC0000016, 0x00040000 | (a_odd - 1) // 2, 0xE0000000 | (bits - 1) << 4]


def kit(words):
    w = K.seeds() + K.asm("ldi s12, #1", "ldi s14, #4") + [K.NOP, K.NOP, 0xC400000E, 0xE02500C6, K.NOP, K.NOP]
    w += words + [K.NOP, K.NOP] + getb(15, 8) + [K.NOP] + getb(13, 8) + [K.NOP, K.NOP]
    return w + K.out_a(15, 0) + K.out_a(13, 1)


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(WORDS.items(), 1):
            K.write(out, name, kit(words))
            with open(os.path.join(out, name + ".stream"), "wb") as s:
                s.write(PATTERN)
            f.write("%d %s one 8\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out91"))
