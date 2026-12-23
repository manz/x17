"""Five-hundred-and-thirty-seventh round: a run of words and 1ac29494 0a200600.

With 06a00016 00b40034 .. running on (1665) two packet-0 cells differ: Y:0x0000 (x17 0x3FD, silicon 0: 41800628's
store of 58200087's s6 through 00040230 40177000's e1) and Y:0x1090 (X:0x14A4: x17 0, silicon 1: the s6 that
1ac29494 0a200600 leaves for 0x13D5).  Kit 463's frames (A / B, p 0 / 1), the word(s), kit 463's dump:
  1385, 1386, 1386s (58200087, 00040230 40177000, 41800628), 13d3, 13d3n (the word, then two nops),
  each _<f>_<p>.
Read 292 bytes.  Wipe first.

    python3 -I mk537.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402

W58200087 = [0x58200087]
W0004023040177000 = [0x00040230, 0x40177000]
W4180062805 = [0x41800628]
W1AC294940A200600 = [0x1AC29494, 0x0A200600]
WORDS = [("58200087", W58200087), ("0004023040177000", W0004023040177000), ("1386s", W58200087 + W0004023040177000 + W4180062805), ("1ac294940a200600", W1AC294940A200600),
         ("13d3n", W1AC294940A200600 + [K.NOP] * 2)]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%s_%d" % (n, f, p), w, f == "B", p) for n, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out537"))
