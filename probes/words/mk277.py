"""Two-hundred-and-seventy-seventh round: 00000016 70040000 .. (does its Y store step e4?).

Silicon at 2cc5db2f 20000202 has e4 0x13C9 where x17 has 0x13C8: the only e4 user on the path before it is
00000016 70040000 ..'s 00000016 70040000 e0856c06 (x17: x16.st2 s7, #0xc, e4, s6: Y[e4] <- s6).  Y:0x13C8 and
0x13C9 planted 0x77 first.  Kit 216's frame (OUT 0x140), p prog.  Read 276 bytes.
  b41       e4 0x13C8, s6 0x55, s7 0x66
  b41_neg   e4 0x13C8, s6 0x55, s7 0x66, e5 0xFFFF (the program's: a step from e5?)
  b41_p0    as b41, p all clear

    python3 -I mk277.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk216  # noqa: E402
from mk216 import frame  # noqa: E402

W0000001670040000 = [0x00000016, 0x70040000, 0xE0856C06]
ST = ("lde e4, #0x13c8", "ldi s6, #0x55", "ldi s7, #0x66")


def planted(words, ps, over):
    plant = []
    for a in (0x13C8, 0x13C9):
        plant += K.asm("ldi s11, #0x77") + [K.NOP] + K.store(11, a) + [K.NOP]
    seeds = K.seeds
    K.seeds, mk216.OUT = (lambda: plant + seeds()), 0x140
    try:
        return frame(words, over=over) if ps is None else frame(words, ps=ps, over=over)
    finally:
        K.seeds, mk216.OUT = seeds, 0x100


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("0000001670040000", planted(W0000001670040000, None, ST)),
        ("0000001670040000_neg", planted(W0000001670040000, None, ST + ("lde e5, #-1",))),
        ("0000001670040000_p0", planted(W0000001670040000, (), ST)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out277"))
