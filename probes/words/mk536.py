"""Five-hundred-and-thirty-sixth round: where 06a00016 00b40034 ..'s jump lands in a kit, and does the
route's long-END shadow (02e00016 02185560 ..) clear Y:0x2EC2?

Kit 535: with p6 the jump is taken but 44029ee6's readout never runs; kit 503's landings (kit q
3380042c .. 44029ee6 with the word near 5a0295f0 60248683) fit q - 15 outside a shadow, 0x1368 here.  Kit 535's
layout with a second readout block at 0x1368 (Y:0x704 / 0x705), and a row carrying the route's
02e00016 02185560 .. to 06a00016 00040004 .. at their own q (02e00016 02185560 ..'s long END, 00e00018 08428066 ..'s p6 <- 1):
  jump3, jump1, fall3 (kit 535's rows), shadow (02e00016 02185560 .. to 06a00016 00040004 ..).
Read 292 bytes; cells 0 .. 5.  Wipe first.

    python3 -I mk536.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk521  # noqa: E402
import mk534  # noqa: E402
import mk535  # noqa: E402

NEAR = 0x1368
SHADOW = [w for q, ws in mk521.WORDS[3:9] for w in ws] + mk534.W06A000160004000401


def place(w, at, block):
    first = at - 8
    assert all(w[k] in mk535.HALT or w[k] == K.NOP for k in range(first, at + len(block)))
    w[first:at + len(block)] = [K.NOP] * 8 + block


def kit(words, p6, start):
    w = mk534.frame()
    if p6:
        w += K.asm("x18.pset p6") + [K.NOP]
    mk535.WORD, keep = start, mk535.WORD
    w = mk535.hops(w)
    mk535.WORD = keep
    assert len(w) == start
    place(w, mk535.LAND, mk535.readout(0))
    if start > NEAR + 10:
        place(w, NEAR, mk535.readout(4))
    return w + words + [K.NOP] * 3 + mk535.readout(2) + mk535.HALT * 0x40


ROWS = [(name, words, p6, mk535.WORD) for name, words, p6 in mk535.ROWS] + [("shadow", SHADOW, False, 0x1369)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, p6, start) in enumerate(ROWS, 1):
            K.write(out, name, kit(words, p6, start))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out536"))
