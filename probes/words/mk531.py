"""Five-hundred-and-thirty-first round: which AAC word leaves A16 = 2 before 0x1C1F.

Kit 529: 0x1C1F does s15 <- A16; mk99: the route's s15 there is 2; kit 530: 0x40E and 0x1A7E leave
A16 alone or 0.  x17 writes no A16 between 0x40E and 0x1C1F; the words there that write a 2 into
some A are 0x1750 (x19.aagu A11), 0xB72 (A12) and 0xDF4 (A2).  Kit 463's A frame (p 0 / 1), A16 <-
0x55, the word, two nops, 0x1C1F as the A16 readout (s15 <- A16), kit 463's dump:
  <q>_<p>: q 1750, 0b72, 0df4, or none (A16 0x55 kept).
Read 292 bytes.  Wipe first.

    python3 -I mk531.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk527  # noqa: E402

WORDS = [
    ("1750", [0x00000019, 0x06000058, 0x00000000, 0x40558001]),
    ("0b72", [0x18C5DAF7, 0xC00E0000, 0x8360040A]),
    ("0df4", [0x02CD35F2, 0xA0100001]),
    ("none", []),
]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%d" % (q, p), w, p) for q, w in WORDS for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, p) in enumerate(rows, 1):
            pre = K.asm("lda A16, #0x55") + [K.NOP] * 2
            K.write(out, name, mk463.kit(pre + w + [K.NOP] * 2 + mk527.W1C1F, False, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out531"))
