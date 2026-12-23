"""Four-hundred-and-seventy-seventh round: how long b0a80001 0000a500 ..'s END lets the program run.

Kit 475: after b0a80001 0000a500 .. (and 8021a016 02185000 ..) the dump's cells 0..2 landed and cell 3 didn't, so 17 to 22
bundles ran after the word, not 759's two.  Each row: s14 <- 0x5A5A (b0a80001 0000a500 .. / 8021a016 02185000 .. write s1), the END word, then a sled of
markers: lde e1, #CELL + i / st.wr #0x3e00, e1, #0xe (Y:[CELL + i] <- s14).  The written cells
count the bundles that ran; _o1 rows put one nop before the sled.  x00end runs 759's control-6
word (two delay bundles) as the reference.  The cells are the dump's (read 292 bytes, wipe first).

    python3 -I mk477.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402

CELL = 0x700
STORE = [0x2007C00F, 0x21C38000]  # st.wr #0x3e00, e1, #0xe: Y:[e1] <- s14 (the dump's own store)
ENDS = [
    ("b0a800010000a500", [0xB0A80001, 0x0000A500, 0xA8000000, 0x005000E8, 0x00040000, 0x00000900, 0x21010000]),
    ("8021a01602185000", [0x8021A016, 0x02185000, 0xE02AA700]),
    ("x00end", [0x00000000, 0x00000000, 0x00000000, 0x00000006, 0x00000000, 0x00000000, 0x00000000]),
]


def kit(word, pad):
    w = K.asm("ldi s14, #0x5a5a") + [K.NOP] + word + [K.NOP] * pad
    for i in range(140):
        w += K.asm("lde e1, #%#x" % (CELL + i)) + STORE
    return w


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_o%d" % (t, pad), kit(w, pad)) for t, w in ENDS for pad in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out477"))
