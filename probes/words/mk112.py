"""Hundred-and-twelfth round: which field names 1343's A?

1343: 44029556 0a100058 0000be00 (x16 jump on p10) loads A16 <- #h[20:5] = 0x14AA.  S1[20:16] =
0x10 is the only field reading 16.  Variants with S1[20:16] = 0x11 / 0x18.  p all 0 (the jump
falls through).  A16 / A17 / A24 = 0x300 / 0x310 / 0x320 before the word; after it markers go
through each: X:[A16] <- 0x1616, X:[A17] <- 0x1717, X:[A24] <- 0x2424.  Host-peek X:[0x14AA] and
X:[0x300], X:[0x310], X:[0x320] after each run (X scrubbed first): the marker at 0x14AA names the A
the word wrote; the one missing from its old cell confirms it.
  f10   S1 = 0a100058 (as found: expect 1200002c at 0x14AA)
  f11   S1 = 0a110058 (01400016 05005000 .. if S1[20:16])
  f18   S1 = 0a180058 (0x2424 if S1[20:16])

    python3 -I mk112.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import kitlib as K  # noqa: E402

HEAD, S2 = 0x44029556, 0x0000BE00
CASES = (("f10", 0x0A100058), ("f11", 0x0A110058), ("f18", 0x0A180058))
MARK = ((16, 0x300, 0x1616), (17, 0x310, 0x1717), (24, 0x320, 0x2424))


def kit(s1):
    w = K.seeds() + K.asm(*K.p_all(0), *["lda A%d, #%#x" % (k, a) for k, a, _ in MARK]) + [K.NOP, K.NOP]
    w += [HEAD, s1, S2, K.NOP, K.NOP, K.NOP]
    for k, _, m in MARK:
        w += K.asm("ldi s9, #%#x" % m, "stx A%d, s9" % k) + [K.NOP]
    return w + [K.NOP, K.NOP]


def main(out):
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, s1) in enumerate(CASES, 1):
            K.write(out, name, kit(s1))
            f.write("%d %s one 0\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out112"))
