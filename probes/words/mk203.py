"""Two-hundred-and-third round: the 0xAA3..0xAA9 loop's words.

fp17: silicon runs 0xAA3.. 49 times a round with p2 0 and s3 0x1F at the 2nd pass, never
through 0x1760 / 0x1761 or 0xAAE.  x17 keeps p2 1 and reads s3 0x64.  prog is x17's p there:
p0..p4, p6, p8, p10, p12..p14.
  aaa_lad       0xAAA 9c05d935 24000506: the ladder, p prog.  20 bytes.
  aaa_lad_none  0xAAA: the ladder, p all 0.  20 bytes.
  aaa_p0        0xAAA: the 69-slot readout, p all 0.  276 bytes.
  aa8_prog      0xAA8 491b816d (ptst p2): the 69-slot readout, p prog.  276 bytes.
  aa8_s3        0xAA8: the 69-slot readout, p prog, s3 0x64 (the program's).  276 bytes.
  aa7_r0        0xAA7 4c2e2107 (rop s3): the 69-slot readout, p0, R1 0, e8 0x64.  276 bytes.
  aa7_r1        0xAA7: the 69-slot readout, p0, R1 1, e8 0x64.  276 bytes.

    python3 -I mk203.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk184 import full  # noqa: E402

AAA = [0x9C05D935, 0x24000506]
AA8 = [0x491B816D]
AA7 = [0x4C2E2107]
PROG_P = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)


def main(out):
    os.makedirs(out, exist_ok=True)
    mk180.WORD = AAA  # mk180.lad reads its module's WORD
    files = (
        ("aaa_lad", mk180.lad(0, PROG_P), 20),
        ("aaa_lad_none", mk180.lad(0, ()), 20),
        ("aaa_p0", full(AAA, 0, ()), 276),
        ("aa8_prog", full(AA8, 0, PROG_P), 276),
        ("aa8_s3", full(AA8, 0, PROG_P, ("ldi s3, #0x64",)), 276),
        ("aa7_r0", full(AA7, 0, (), ("rimm R1, #0x0", "lde e8, #0x64")), 276),
        ("aa7_r1", full(AA7, 0, (), ("rimm R1, #0x1", "lde e8, #0x64")), 276),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out203"))
