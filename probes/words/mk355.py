"""Three-hundred-and-fifty-fifth round: which word of 80a00010 a80a0000's loop body stores through e8.

Silicon's packet 0 has Y:0x13BA = 1 at the first arrival of 00000003 09380020 .. (x17: 0), with e8 = 0x13BA at
80a00010 a80a0000 and every other checked register as x17 has it: the store lies in the loop body 00027557 0006a200 .. ..
80000010 30f87c05 (or 4400040d .. d005d8e6).  Kit 351's m frame for each body word: Y:0x900 .. 0x907 <- 0xA0 ..
0xA7, zero seeds but e8 = 0x904 and s5 = 8, p all P, the word, then Y:0x900 .. 0x907 and e8 out
(slots 0 .. 8).  Read 36 bytes.  Wipe first.

    python3 -I mk355.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
from mk351 import kit  # noqa: E402

WORDS = {0x000275570006A200: [0x00027557, 0x0006A200, 0x80040400],
         0x0000001736030080: [0x00000017, 0x36030080, 0x40002C06],
         0x000000180004018089F00555: [0x00000018, 0x00040180, 0x89F00555, 0x86000001],
         0xD005D8E6: [0xD005D8E6]}


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        i = 0
        for q, word in WORDS.items():
            for p in (0, 1):
                i += 1
                K.write(out, "m_%x_%d" % (q, p), kit(word, p))
                f.write("%d m_%x_%d one 36\n" % (i, q, p))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out355"))
