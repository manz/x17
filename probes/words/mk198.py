"""Hundred-and-ninety-eighth round: the x03 x17 traps on at 078001c3 00000050 ..,
078001c3 00000050 01464000 56100001 00004006 80302410.

x17's p there: p0..p6, p8, p10, p12..p14; silicon's p6 / p7 may be swapped (p7 instead of p6).
Kit 184's frames:
  lad_x17, lad_sil   the ladder.  20 bytes.
  full_x17, full_sil the 69-slot readout.  276 bytes.
  p0                 the 69-slot readout, p all 0.  276 bytes.
  far                the 69-slot readout, x17's p, e3 0x5000 / e4 0x1234.  276 bytes.

    python3 -I mk198.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk184 import FAR, full  # noqa: E402

WORD = [0x078001C3, 0x00000050, 0x01464000, 0x56100001, 0x00004006, 0x80302410]
X17 = (1, 2, 3, 4, 5, 6, 8, 10, 12, 13, 14)
SIL = (1, 2, 3, 4, 5, 7, 8, 10, 12, 13, 14)


def main(out):
    os.makedirs(out, exist_ok=True)
    mk180.WORD = WORD  # mk180.lad reads its module's WORD
    files = (
        ("lad_x17", mk180.lad(0, X17), 20),
        ("lad_sil", mk180.lad(0, SIL), 20),
        ("full_x17", full(WORD, 0, X17), 276),
        ("full_sil", full(WORD, 0, SIL), 276),
        ("p0", full(WORD, 0, ()), 276),
        ("far", full(WORD, 0, X17, FAR), 276),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out198"))
