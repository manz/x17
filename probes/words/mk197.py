"""Hundred-and-ninety-seventh round: a2000010 be07636d a2000010 be07636d (x17: bcc #0xe, #0x16d).

Silicon: e11 0x31 -> 0x30 and e13 0x11F -> 0x13CE (e15's value) between a2000010 be07636d and 404003aa.
  lad_sil    the ladder, p as silicon has it at 404003aa (p0..p4, p7, p8, p10, p12..p14).  20 bytes.
  lad_x17    the ladder, x17's p there (p0..p4, p6, p8, p10, p12..p14).  20 bytes.
  full_sil   e11 0x31, e13 0x11F, e15 0x13CE, p silicon's; the word, a 0x70-nop sled, the 69-slot
             readout, then slots 69 e13, 70 e15.  284 bytes.
  full_x17   the same with x17's p.
  full_far   p silicon's, e11 0x500, e13 0x1234, e15 0x2345.

    python3 -I mk197.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402
from mk177 import readout  # noqa: E402
from mk187 import p_lines  # noqa: E402

WORD = [0xA2000010, 0xBE07636D]
SIL = (1, 2, 3, 4, 7, 8, 10, 12, 13, 14)
X17 = (1, 2, 3, 4, 6, 8, 10, 12, 13, 14)


def full(ps, e11, e13, e15):
    pre = ["lde e11, #%#x" % e11, "lde e13, #%#x" % e13, "lde e15, #%#x" % e15, *p_lines(0, ps)]
    w = K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + WORD + [K.NOP] * 0x70 + readout()
    return w + K.out_e(13, 69) + K.out_e(15, 70)


def main(out):
    os.makedirs(out, exist_ok=True)
    mk180.WORD = WORD  # mk180.lad reads its module's WORD
    files = (
        ("lad_sil", mk180.lad(0, SIL), 20),
        ("lad_x17", mk180.lad(0, X17), 20),
        ("full_sil", full(SIL, 0x31, 0x11F, 0x13CE), 284),
        ("full_x17", full(X17, 0x31, 0x11F, 0x13CE), 284),
        ("full_far", full(SIL, 0x500, 0x1234, 0x2345), 284),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, n) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out197"))
