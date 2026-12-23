"""Two-hundred-and-seventieth round: 00c00019 66041006 ..'s X store and 00e00018 08428004 ..'s s7 source.

Kit 269: 00c00019 66041006 .. writes s6 <- e3 + R6, A12 <- A8; 00e00018 08428004 .. writes e1 + 1, A8 + 1 and s7 = s6 alone
(0x623, 3) but 0 after 00c00019 66041006 ...  X planted first in the frame through fact 1330's word (kit 255),
X:0x480 <- 0x1111, 0x481 <- 0x2222, 0x700 <- 0x3333.  Kit 216's frame (OUT 0x140), p prog.
Read 276 bytes.
  a_x       00e00018 08428004 .. alone; A12 0x480, A8 0x481, s6 0x55
  a_x8      00e00018 08428004 .. alone; A12 0x700, A8 0x480, s6 0x55
  pair_x    00c00019 66041006 .., 00e00018 08428004 ..; s6 0x55, e3 0x1F, R6 0xFFE4 (00c00019 66041006 ..'s s6 3), A12 0x480, A8 0x481
  b36_27    00c00019 66041006 .. then 00000122 00000108 .. (s7 <- X[A12]); state as pair_x but A8 0x480, so A12 stays 0x480 and
            00000122 00000108 .. reads X[0x480]: 0x1111 untouched, 3 / 0x55 = 0xB36 stored new / old s6 there

    python3 -I mk270.py [OUTDIR]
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
from mk255 import XST  # noqa: E402
from mk269 import W00C0001966041006, W00E0001808428004  # noqa: E402

PLANT = ((0x480, 0x1111), (0x481, 0x2222), (0x700, 0x3333))


def planted(words, over):
    plant = []
    for a, v in PLANT:
        plant += K.asm("lda A1, #0x%x" % a, "ldi s3, #0x%x" % v) + [K.NOP] + XST + [K.NOP]
    seeds = K.seeds
    K.seeds, mk216.OUT = (lambda: plant + seeds()), 0x140
    try:
        return frame(words, over=over)
    finally:
        K.seeds, mk216.OUT = seeds, 0x100


def main(out):
    os.makedirs(out, exist_ok=True)
    pair = ("ldi s6, #0x55", "lde e3, #0x1f", "rimm R6, #0xffe4", "lda A12, #0x480", "lda A8, #0x481")
    files = (
        ("a_x", planted(W00E0001808428004, ("lda A12, #0x480", "lda A8, #0x481", "ldi s6, #0x55"))),
        ("a_x8", planted(W00E0001808428004, ("lda A12, #0x700", "lda A8, #0x480", "ldi s6, #0x55"))),
        ("pair_x", planted(W00C0001966041006 + W00E0001808428004, pair)),
        ("00c0001966041006_27", planted(W00C0001966041006 + W0000012200000108, pair[:3] + ("lda A12, #0x480", "lda A8, #0x480"))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out270"))
