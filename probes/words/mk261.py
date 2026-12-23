"""Two-hundred-and-sixty-first round: does control leave 1c007ff6 10870606 .. to 1d0330e3 00000018 .. in the program's state?

Fingerprint stubs fire at 1c007ff6 10870606 .. and 00000122 00000108 .. in packet 0 but not at 10c00137 9006a800 .. or 1d0330e3 00000018 .., while kit
216's single-word frames saw no jump.  The program's layout 1c007ff6 10870606 .., 00000122 00000108 .., 10c00137 9006a800 .., 1d0330e3 00000018 .. (0x12
syllables), then fifteen R markers, from the program's state at 1c007ff6 10870606 ..: e1 = e2 0x2A70, e3 0x1F,
e8 0x2E70, e9 0x3FD, s6 0x1F, A8 0x480, Y:0x2A70 .. 0x2A73 <- 0x1F, p as x17 has it (p0, p3,
p5, p6, p8, p10, p12 .. p14; p4 clear).  Kit 216's frame (OUT 0x140).  Read 276 bytes.
  lay_prog    as above
  lay_p4      p4 set too
  lay_b27     00000122 00000108 .., 10c00137 9006a800 .., 1d0330e3 00000018 .. only (from 0xB27, state after 1c007ff6 10870606 ..: s6 0xFFFFE1, A12 0x480,
              e8 0x3FF)
e1's step counts 00000122 00000108 ..'s runs (+1 each); skipped markers name a jump.

    python3 -I mk261.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk216  # noqa: E402
from mk216 import frame  # noqa: E402
from mk251 import W0000012200000108  # noqa: E402
from mk256 import W10C001379006A800  # noqa: E402
from mk258 import W1C007FF610870606, W1D0330E300000018  # noqa: E402

PS = (3, 5, 6, 8, 10, 12, 13, 14)
STATE = ("lde e1, #0x2a70", "lde e2, #0x2a70", "lde e3, #0x1f", "lde e8, #0x2e70", "lde e9, #0x3fd",
         "ldi s6, #0x1f", "lda A8, #0x480")


def run(words, ps, over):
    plant = []
    for a in range(0x2A70, 0x2A74):
        plant += K.asm("ldi s11, #0x1f") + [K.NOP] + K.store(11, a) + [K.NOP]
    seeds = K.seeds
    K.seeds, mk216.OUT = (lambda: plant + seeds()), 0x140
    try:
        return frame(words, ps=ps, over=over)
    finally:
        K.seeds, mk216.OUT = seeds, 0x100


def main(out):
    os.makedirs(out, exist_ok=True)
    after = ("lde e1, #0x2a70", "lde e3, #0x1f", "lde e8, #0x3ff", "lde e9, #0x3fd", "ldi s6, #-0x1f",
             "lda A8, #0x480", "lda A12, #0x480")
    files = (
        ("lay_prog", run(W1C007FF610870606 + W0000012200000108 + W10C001379006A800 + W1D0330E300000018, PS, STATE)),
        ("lay_p4", run(W1C007FF610870606 + W0000012200000108 + W10C001379006A800 + W1D0330E300000018, tuple(sorted(PS + (4,))), STATE)),
        ("lay_b27", run(W0000012200000108 + W10C001379006A800 + W1D0330E300000018, PS, after)),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out261"))
