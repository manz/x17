"""Four-hundred-and-eighty-fourth round: a long END after a cancelled stop.

Kit 483: a not-taken x03 jr inside a long END's shadow cancels the stop.  On the route 40000003 1fc80001 ..
falls through that way, then 8021a016 02185000 ..'s END comes up, and silicon still runs 00000002 2000a118 .. / 00000003 00000002 ..
(mk89) where a fresh END would have stopped fetch 27 on.  Kit 477's sled (s14 <- 0x5A5A; lde e1,
#0x700 + i / st.wr), cells counted:
  cancel_end: p7 clear, b0a80001 0000a500 ..'s END, 1 pair, 40000003 1fc80001 .. (not taken: cancels), 2 pairs, 8021a016 02185000 ..'s
              END, then the sled.  A fresh END stops at 3 + 9 = 12 cells; run on gives 140.
  end_only:   p7 clear, 8021a016 02185000 ..'s END, then the sled (9 as kit 477's 1492_o0).
  cancel_x00: as cancel_end with 759's x00 END in place of 8021a016 02185000 .. (two bundles on).
Read 292 bytes.  Wipe first.

    python3 -I mk484.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk477  # noqa: E402
import mk478  # noqa: E402

E146E, E1492, X00 = (w for _, w in mk477.ENDS)
W1487 = mk478.WORDS[0][1]


def sled(n, start):
    w = []
    for j in range(n):
        w += K.asm("lde e1, #%#x" % (mk477.CELL + start + j)) + mk477.STORE
    return w


def kit(parts):
    return K.asm("ldi s14, #0x5a5a", "x18.pclr p7") + [K.NOP] + parts


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [
        ("cancel_end", kit(E146E + sled(1, 0) + W1487 + sled(2, 1) + E1492 + sled(137, 3))),
        ("end_only", kit(E1492 + sled(140, 0))),
        ("cancel_x00", kit(E146E + sled(1, 0) + W1487 + sled(2, 1) + X00 + sled(137, 3))),
    ]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out484"))
