"""Five-hundred-and-tenth round: what 00e5db19 01442000 ..'s p7 compares R6 against.

Kits 504 - 506 bound a constant K to 0x100 .. 0xFFF, but ck105 has p7 = 1 at 2fc00012 2c080010 after the
route's second pass with R6 = 2.  p7 <- R6 > X with X = 1 on the route fits both passes; s8 (A
frame 01764c02 00000118 ..) and A9 (0x290) are 1 there.  Kit 463's A frame, p all 0, then the presets, 00e5db19 01442000 .., kit
476's s9 <- e1 copy:
  r6_500 (s8 -> 0, A9 -> 1), r6_500_a9_600, r6_500_s8_400, r6_2_a9_1, r6_1_a9_1, r6_2_s8_1,
  r6_1_s8_1.
Read 292 bytes.  Wipe first.

    python3 -I mk510.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

W00E5DB1901442000 = [0x00E5DB19, 0x01442000, 0x3B000000, 0x01D5B001]
ROWS = [
    ("r6_500", ["rimm R6, #0x500"]),
    ("r6_500_a9_600", ["rimm R6, #0x500", "lda A9, #0x600"]),
    ("r6_500_s8_400", ["rimm R6, #0x500", "ldi s8, #0x400"]),
    ("r6_2_a9_1", ["rimm R6, #0x2", "lda A9, #0x1"]),
    ("r6_1_a9_1", ["rimm R6, #0x1", "lda A9, #0x1"]),
    ("r6_2_s8_1", ["rimm R6, #0x2", "ldi s8, #0x1"]),
    ("r6_1_s8_1", ["rimm R6, #0x1", "ldi s8, #0x1"]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, lines) in enumerate(ROWS, 1):
            K.write(out, name, mk463.kit(K.asm(*lines) + [K.NOP] + W00E5DB1901442000 + [K.NOP] + mk476.E1S9, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out510"))
