"""Five-hundred-and-eighteenth round: where 2002552f 60638000, 41c00628 and 40429e6f 20438064's stores land.

ck119 / pkt_k1: silicon ends packet 0 with Y:0x2E8A = 0x1A00 (x17's 2002552f 60638000, st.sel, zeroes it
after c0142430 40172109 writes it) and Y:0x14F3 = 1 (no x17 writer; 4040024a reads it, 20029e4f 20c38000 / 41c00628
store next door at 0a00000c).  Kit 463's frames; Y:0x6FF / 0x700 / 0x701 <- 0x55 / 0x66 / 0x77
(kit 477's store), e1 <- 0x700, the word, then s9 / s10 / s11 <- Y:0x6FF / 0x700 / 0x701 (dld)
in place of kit 476's copy:
  <q>_<f>_<p>.
Read 292 bytes.  Wipe first.

    python3 -I mk518.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402
import mk477  # noqa: E402

WORDS = [
    (0x2002552F60638000, [0x2002552F, 0x60638000]),
    (0x41C0062807, [0x41C00628]),
    (0x40429E6F20438064, [0x40429E6F, 0x20438064]),
]
CELLS = ((0x6FF, 0x55), (0x700, 0x66), (0x701, 0x77))


def body(word):
    pre = []
    for a, v in CELLS:
        pre += K.asm(*K.load24(14, v)) + K.asm("lde e1, #%#x" % a) + mk477.STORE
    pre += K.asm("lde e1, #0x700")
    post = K.asm("lde e2, #0x6ff", "dld s0, A0, s9, e2", "lde e2, #0x700", "dld s0, A0, s10, e2",
                 "lde e2, #0x701", "dld s0, A0, s11, e2")
    return pre + [K.NOP] + word + [K.NOP] + post + [K.NOP]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%04x_%s_%d" % (q, f, p), w, f == "B", p) for q, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(body(w), b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out518"))
