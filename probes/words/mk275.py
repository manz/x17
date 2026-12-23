"""Two-hundred-and-seventy-fifth round: 005001c3 00480008 .. to 4180028a (e4 and s6 one step off at 4405dae6).

Silicon at 4405dae6 (arrival 2) has e4 0x2ED7 and s6 1 where x17 has 0x2ED6 and 0: between 9c05d895 660003c0
and 4405dae6 x17 runs 005001c3 00480008 .. (005001c3 00480008 18006000 08000000 00000000 0020c010, a jump to 0d0999cb
reading Y[e1]) with slots 5005dac6 (5005dac6: e4 <- #0x2ED6) and 4180028a (4180028a: R6 <- Y[e4]),
then 0d0999cb / 4c7f41cb.  Y planted first (0x2EC4 <- 0x77, 0x2ED6 <- 0x1234, 0x2ED7 <- 0x2345).
Kit 216's frame (OUT 0x140), p prog.  Read 276 bytes.
  b70       4180028a alone; e4 0x2ED6
  b6f_70    5005dac6, 4180028a
  b69       005001c3 00480008 .. alone; e1 0x2EC4 (its markers show the jump)
  lay       005001c3 00480008 .., 5005dac6, 4180028a at their offsets (005001c3 00480008 .. + 6, + 7); e1 0x2EC4

    python3 -I mk275.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk216  # noqa: E402
from mk216 import frame  # noqa: E402

W005001C300480008 = [0x005001C3, 0x00480008, 0x18006000, 0x08000000, 0x00000000, 0x0020C010]
W5005DAC6 = [0x5005DAC6]
W4180028A = [0x4180028A]
PLANT = ((0x2EC4, 0x77), (0x2ED6, 0x1234), (0x2ED7, 0x2345))


def planted(words, over):
    plant = []
    for a, v in PLANT:
        plant += K.asm("ldi s11, #0x%x" % v) + [K.NOP] + K.store(11, a) + [K.NOP]
    seeds = K.seeds
    K.seeds, mk216.OUT = (lambda: plant + seeds()), 0x140
    try:
        return frame(words, over=over)
    finally:
        K.seeds, mk216.OUT = seeds, 0x100


def main(out):
    os.makedirs(out, exist_ok=True)
    files = (
        ("4180028a", planted(W4180028A, ("lde e4, #0x2ed6",))),
        ("5005dac6_70", planted(W5005DAC6 + W4180028A, ())),
        ("005001c300480008", planted(W005001C300480008, ("lde e1, #0x2ec4",))),
        ("lay", planted(W005001C300480008 + W5005DAC6 + W4180028A, ("lde e1, #0x2ec4",))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out275"))
