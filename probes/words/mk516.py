"""Five-hundred-and-sixteenth round: which unseeded register ac8491f7 0002a005 ..'s s10 load reads through.

Kit 515: s10 = 0xFFBF8F in every row, whatever s10 held and whatever 080711f7 d802a011 .. / 30f09064 00000500 .. ran first,
repeatable run to run; A11 += 1 per pass.  X:[A11] holds kit 463's plant 0xE000B there, so A11 is
not the pointer; kit 514's 0xFFDC0F came from another image, so the address is one the loader
leaves.  Kit 463's A frame, p all 0; one register set first, then ac8491f7 0002a005 .., kit 476's s9 <- e1 copy:
  base; a0 (A0 <- 0x2B0: X 0xE000B), a16 (A16 <- 0x2C0: 0xE000C), a27 (A27 <- 0x2A0: 0xE000A),
  r0 (R0 <- 0x2B0), s0 (s0 <- 0x55), e0 (e0 <- 0x1010).
Read 292 bytes.  Wipe first.

    python3 -I mk516.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk476  # noqa: E402

WAC8491F70002A005 = [0xAC8491F7, 0x0002A005, 0xCA006802]
PRE = [
    ("base", []),
    ("a0", ["lda A0, #0x2b0"]),
    ("a16", ["lda A16, #0x2c0"]),
    ("a27", ["lda A27, #0x2a0"]),
    ("r0", ["rimm R0, #0x2b0"]),
    ("s0", ["ldi s0, #0x55"]),
    ("e0", ["lde e0, #0x1010"]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, pre) in enumerate(PRE, 1):
            w = (K.asm(*pre) if pre else []) + [K.NOP] + WAC8491F70002A005 + [K.NOP] + mk476.E1S9
            K.write(out, name, mk463.kit(w, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out516"))
