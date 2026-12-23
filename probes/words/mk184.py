"""Hundred-and-eighty-fourth round: the next three words past 1403 (990281e3 a0000119 .., 1e000019 500d0603 .., 86000019 00061214 ..), each alone.

  A 990281e3 a0000119 ..  990281e3 a0000119 180d2000 1a000006 00004832 303e4000 (1402 / 1403's x03 family)
  B 1e000019 500d0603 ..  1e000019 500d0603 00cc0000 00030030
  C 86000019 00061214 ..  86000019 00061214 09e42000 21d38000
Per word X: kit 180's frames.
  X_lad    the ladder (word at J = 0x400; s12 2 fall-through, 1 low, 3 high), p prog.  20 bytes.
  X_full   the 69-slot readout, p prog.  276 bytes.
  X_p0     the 69-slot readout, p all 0.  276 bytes.
  X_far    the 69-slot readout, p prog, e3 0x5000 / e4 0x1234.  276 bytes.
prog: x17's p at 990281e3 a0000119 .. (p0..p4, p6, p8..p10, p12..p14).

    python3 -I mk184.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk180  # noqa: E402

WORDS = (
    ("a", [0x990281E3, 0xA0000119, 0x180D2000, 0x1A000006, 0x00004832, 0x303E4000]),
    ("b", [0x1E000019, 0x500D0603, 0x00CC0000, 0x00030030]),
    ("c", [0x86000019, 0x00061214, 0x09E42000, 0x21D38000]),
)
PROG_P = (1, 2, 3, 4, 6, 8, 9, 10, 12, 13, 14)
FAR = ("lde e3, #0x5000", "lde e4, #0x1234")


def full(word, p, ps, over=()):
    pre = [*over, *mk180.p_lines(p, ps)]
    return K.seeds() + K.asm(*pre) + [K.NOP, K.NOP] + word + [K.NOP] * 12 + mk180.readout()


def main(out):
    os.makedirs(out, exist_ok=True)
    i = 0
    with open(os.path.join(out, "INDEX"), "w") as f:
        for tag, word in WORDS:
            mk180.WORD = word  # mk180.lad reads its module's WORD
            files = ((tag + "_lad", mk180.lad(0, PROG_P), 20), (tag + "_full", full(word, 0, PROG_P), 276),
                     (tag + "_p0", full(word, 0, ()), 276), (tag + "_far", full(word, 0, PROG_P, FAR), 276))
            for name, words, n in files:
                i += 1
                K.write(out, name, words)
                f.write("%d %s one %d\n" % (i, name, n))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out184"))
