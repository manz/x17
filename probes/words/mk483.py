"""Four-hundred-and-eighty-third round: what an x03 jr does inside an END's shadow.

Kit 482: after b0a80001 0000a500 ..'s END, a not-taken 40000003 1fc80001 .. (p7 clear) cancelled the stop (all 140 sled
cells), and a taken one (p7 set, q - 14 by fact 394) wrote cells 0, 1, 2, 4, 5, 6 only: no
backward landing gives that.  Kit 477's sled (s14 <- 0x5A5A; lde e1, #0x700 + i / st.wr), with
the jump word after K pairs:
  t87_K   p7 set,   40000003 1fc80001 .. (jr -14 on p7),        K = 0, 1, 2, 4
  n87_K   p7 clear, 40000003 1fc80001 ..,                        K = 0, 4
  ta1_K   p7 set,   00000003 3fe8a119 .. (jr -6 on p7),          K = 2
  na1_K   p7 clear, 00000003 3fe8a119 ..,                        K = 2
  c1_K    00000003 00000002 .. (x03 with no jr, w2[28] = 0),     K = 2
  noend   p7 set, 40000003 1fc80001 .. after 2 pairs, no END (the jump outside a shadow)
Read 292 bytes.  Wipe first.

    python3 -I mk483.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk477  # noqa: E402
import mk478  # noqa: E402

W1487 = mk478.WORDS[0][1]
W14A1 = mk478.WORDS[1][1]
W0000000300000002 = [0x00000003, 0x00000002, 0x0140E000, 0x04002008, 0x0004683C, 0x00140102]


def kit(word, k, p7, end=True):
    w = K.asm("ldi s14, #0x5a5a", "x18.pset p7" if p7 else "x18.pclr p7") + [K.NOP]
    if end:
        w += mk477.ENDS[0][1]
    for j in range(140):
        if j == k:
            w += word
        w += K.asm("lde e1, #%#x" % (mk477.CELL + j)) + mk477.STORE
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("t87_%d" % k, kit(W1487, k, True)) for k in (0, 1, 2, 4)]
    rows += [("n87_%d" % k, kit(W1487, k, False)) for k in (0, 4)]
    rows += [("ta1_2", kit(W14A1, 2, True)), ("na1_2", kit(W14A1, 2, False)), ("c1_2", kit(W0000000300000002, 2, False))]
    rows += [("noend", kit(W1487, 2, True, end=False))]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out483"))
