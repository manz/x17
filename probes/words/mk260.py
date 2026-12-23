"""Two-hundred-and-sixtieth round: where 1d0330e3 00000018 ..'s e3 is loaded from.

Kit 259: 1d0330e3 00000018 ..'s e3 is no e / p function (9c0350ae 50040595 in all 17 files; kit 258 gave 0x10AA with the
same seeds), so it is a load whose memory differed between the two runs.  Plants at the seed
addresses, first in the frame (X through fact 1330's word, Y through K.store; the seeds restore
A1, e1, s1, s3, s11 after).  Kit 216's frame (OUT 0x300), p prog.  Read 276 bytes.
  pa    X:[0x200 + 0x10k] <- 0x3300 + k, Y:[0x200 + 0x10k] <- 0x4400 + k  (the A_k seeds)
  pe    X:[0x1000 + 0x10k] <- 0x5500 + k, Y:[0x1000 + 0x10k] <- 0x6600 + k  (the e_k seeds)
e3 0xTTkk names the space (TT) and the register (k).

    python3 -I mk260.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk216  # noqa: E402
from mk216 import frame  # noqa: E402
from mk255 import XST  # noqa: E402
from mk258 import W1D0330E300000018  # noqa: E402


def planted(base, xv, yv):
    plant = []
    for k in range(1, 16):
        a = base + 0x10 * k
        plant += K.asm("lda A1, #0x%x" % a, "ldi s3, #0x%x" % (xv + k)) + [K.NOP] + XST + [K.NOP]
        plant += K.asm("ldi s11, #0x%x" % (yv + k)) + [K.NOP] + K.store(11, a) + [K.NOP]
    seeds = K.seeds
    K.seeds, mk216.OUT = (lambda: plant + seeds()), 0x300
    try:
        return frame(W1D0330E300000018)
    finally:
        K.seeds, mk216.OUT = seeds, 0x100


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (("pa", planted(0x200, 0x3300, 0x4400)), ("pe", planted(0x1000, 0x5500, 0x6600)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out260"))
