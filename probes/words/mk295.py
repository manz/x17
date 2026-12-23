"""Two-hundred-and-ninety-fifth round: kit 294's sources.

Kit 294 at x17's 18c5daf7 c00e0000 .. state: 42e40227 e1 1 -> 2, R11 1 -> 2; 18c5daf7 c00e0000 .. e4 <- 0x2ED7, s6 <- 1, A12 <- 1;
00c5d899 02142000 .. e1 <- 0x2EC4, s6 <- 1, p4 <- 1 alone but p4 0 after 18c5daf7 c00e0000 ..; 1c000015 26c383a0 nothing visible.  Kit
294's state and planting unless noted.  Read 276 bytes.
  w71_e     42e40227, e1 5, R11 0x20
  w72_r     18c5daf7 c00e0000 .., R6 7, Y:0x2ED6 0x33, e1 0x11
  w75_post  00c5d899 02142000 .. with 18c5daf7 c00e0000 ..'s writes in: e4 0x2ED7, s6 1, A12 1
  w75_s6    00c5d899 02142000 .. with s6 1 only
  w79_p4    1c000015 26c383a0, p4 set

    python3 -I mk295.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk216  # noqa: E402
import mk275  # noqa: E402
from mk285 import PP  # noqa: E402
from mk294 import PLANT, ST, W71, W72, W75, W79  # noqa: E402


def planted(words, over=(), ps=PP, plant=PLANT):
    mk275.PLANT = plant
    frame = mk216.frame
    mk275.frame = lambda w, over=(): frame(w, ps=ps, over=over)
    try:
        return mk275.planted(words, ST + tuple(over))
    finally:
        mk275.frame = frame


def main(out):
    os.makedirs(out, exist_ok=True)
    y33 = tuple((a, 0x33 if a == 0x2ED6 else v) for a, v in PLANT)
    files = (
        ("w71_e", planted(W71, ("lde e1, #5", "rimm R11, #0x20"))),
        ("w72_r", planted(W72, ("rimm R6, #7", "lde e1, #0x11"), plant=y33)),
        ("w75_post", planted(W75, ("lde e4, #0x2ed7", "ldi s6, #1", "lda A12, #1"))),
        ("w75_s6", planted(W75, ("ldi s6, #1",))),
        ("w79_p4", planted(W79, ps=tuple(sorted(set(PP) | {4})))),
    )
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(files, 1):
            K.write(out, name, words)
            f.write("%d %s one 276\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out295"))
