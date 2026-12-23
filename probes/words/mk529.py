"""Five-hundred-and-twenty-ninth round: which register 43e00019 08010000 .. puts in s15.

mk99: on the route 43e00019 08010000 .. takes s15 from 0x880 to 2 (A1 0 after, ck127); kit 527: in kit 463's
frame it gives s15 0 and A1 0xA04 / 0xD04 (A16 unseeded).  x17 has s15 = A1 = AGU3 fn 5 = A16.
Kit 463's A frame, p 0, one register set, the word, kit 463's dump:
  <reg>: none, A16 0x55, A16 2, A11 2, R2 2, s9 0x77, A1 0x2C0, R0 2 (rimm), e2 2.
Read 292 bytes.  Wipe first.

    python3 -I mk529.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk527  # noqa: E402

SETS = [
    ("none", []),
    ("a16x", ["lda A16, #0x55"]),
    ("a16", ["lda A16, #0x2"]),
    ("a11", ["lda A11, #0x2"]),
    ("r2", ["rimm R2, #0x2"]),
    ("s9", ["ldi s9, #0x77"]),
    ("a1", ["lda A1, #0x2C0"]),
    ("e2", ["lde e2, #0x2"]),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, lines) in enumerate(SETS, 1):
            pre = K.asm(*lines) + [K.NOP] * 2 if lines else []
            K.write(out, name, mk463.kit(pre + mk527.W43E0001908010000, False, 0))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out529"))
