"""Five-hundred-and-thirty-fifth round: does 06a00016 00b40034 ..'s taken jump clear Y:0x2EC2?

Kit 534: with p6 clear none of 06a00016 00b40034 .. / 02e00016 02145560 .. / 06a00016 00040004 .., alone or in order, touches Y:0x2EC2; on
the route it is 2 after 00e00018 08428066 .. and 0 at the landing (mk104 .. mk107).  The words sit at their
route q, so the landing is 44029ee6 whether the target is absolute or relative.  Layout: kit 534's
frame (p6 set where the row says) at q 0, br hops over 0x1A5 .. 0x1B6 (eight nops, then Y:0x700 /
0x701 <- Y:0x2EC2 / 0x2EC3 at 44029ee6) to the words at 06a00016 00b40034 .., halts in the gaps; then the words,
three nops, Y:0x702 / 0x703 <- Y:0x2EC2 / 0x2EC3 (the fall-through's), halts:
  jump3 (p6, the three words), jump1 (p6, 06a00016 00b40034 .. and two nops), fall3 (p6 clear, the three words).
Read 292 bytes; cells 0 .. 3.  Wipe first.

    python3 -I mk535.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk534  # noqa: E402

HALT = K.asm("x17.halt")
LAND = 0x1AD
WORD = 0x1377


def readout(cell):
    w = []
    for i in range(2):
        w += K.asm("lde e2, #%#x" % (0x2EC2 + i)) + [0x64102049] + K.asm("lde e1, #%#x" % (0x700 + cell + i))
        w += [0x2007C00F, 0x21238000]  # Y:[e1] <- s9
    return w


def hops(w):
    """br hops (offset < 0x200) from the end of w to WORD, halts (then nops) in each gap."""
    pos = len(w)
    while pos < WORD:
        t = min(pos + 0x1F0, WORD)
        w += K.asm("br #0x0, #%#x" % (t - pos)) + [K.NOP, K.NOP]
        while len(w) + len(HALT) <= t:
            w += HALT
        w += [K.NOP] * (t - len(w))
        pos = t
    return w


def kit(words, p6):
    w = mk534.frame()
    if p6:
        w += K.asm("x18.pset p6") + [K.NOP]
    assert len(w) + 3 < LAND - 8
    w = hops(w)
    assert len(w) == WORD
    land = [K.NOP] * 8 + readout(0)
    first = LAND - 8
    # The landing block must sit inside one hop's halt gap.
    assert all(w[k] in HALT or w[k] == K.NOP for k in range(first, first + len(land)))
    w[first:first + len(land)] = land
    return w + words + [K.NOP] * 3 + readout(2) + HALT * 0x40


ROWS = [("jump3", mk534.W06A0001600B40034 + mk534.W02E0001602145560 + mk534.W06A000160004000401, True), ("jump1", mk534.W06A0001600B40034 + [K.NOP] * 2, True),
        ("fall3", mk534.W06A0001600B40034 + mk534.W02E0001602145560 + mk534.W06A000160004000401, False)]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words, p6) in enumerate(ROWS, 1):
            K.write(out, name, kit(words, p6))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out535"))
