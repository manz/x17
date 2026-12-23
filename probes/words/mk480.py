"""Four-hundred-and-eightieth round: does an END inside an END's shadow restart the count.

Packet 0 halted at b0a80001 0000a500 .. (no END, no shadow) matches x17; the real END leaves cells x17 never
writes (Y:0x14F1..0x14F3, 0x2E80 block, 40000005..0x1091).  On the route the shadow's 11th bundle
is 8021a016 02185000 .., itself an END (kit 477: 18 bundles).  Rows (kit 477's sled: s14 <- 0x5A5A, then
lde e1, #0x700 + i / st.wr #0x3e00, e1, #0xe; written cells count the bundles that ran):
  nest_K: b0a80001 0000a500 ..'s END, K marker pairs, 8021a016 02185000 ..'s END, then the sled.  Total cells K + 9 if
          the nested END restarts the 18-bundle count, (18 - 1 - 2K) / 2 + K if it doesn't.
  flat_K: the same with 8021a016 02185000 .. replaced by a nop.
Read 292 bytes.  Wipe first.

    python3 -I mk480.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk477  # noqa: E402

E146E = mk477.ENDS[0][1]
E1492 = mk477.ENDS[1][1]


def kit(k, nested):
    w = K.asm("ldi s14, #0x5a5a") + [K.NOP] + E146E
    cell = 0
    for _ in range(k):
        w += K.asm("lde e1, #%#x" % (mk477.CELL + cell)) + mk477.STORE
        cell += 1
    w += E1492 if nested else [K.NOP]
    for _ in range(140 - k):
        w += K.asm("lde e1, #%#x" % (mk477.CELL + cell)) + mk477.STORE
        cell += 1
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%d" % (t, k), kit(k, t == "nest")) for t in ("nest", "flat") for k in (0, 2, 4)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out480"))
