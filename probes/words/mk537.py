"""Five-hundred-and-thirty-seventh round: AAC 0x1385 .. 0x1388 and 0x13D3.

With 0x1377 running on (1665) two packet-0 cells differ: Y:0x0000 (x17 0x3FD, silicon 0: 0x1388's
store of 0x1385's s6 through 0x1386's e1) and Y:0x1090 (X:0x14A4: x17 0, silicon 1: the s6 that
0x13D3 leaves for 0x13D5).  Kit 463's frames (A / B, p 0 / 1), the word(s), kit 463's dump:
  1385, 1386, 1386s (0x1385, 0x1386, 0x1388), 13d3, 13d3n (the word, then two nops),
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

W1385 = [0x58200087]
W1386 = [0x00040230, 0x40177000]
W1388 = [0x41800628]
W13D3 = [0x1AC29494, 0x0A200600]
WORDS = [("1385", W1385), ("1386", W1386), ("1386s", W1385 + W1386 + W1388), ("13d3", W13D3),
         ("13d3n", W13D3 + [K.NOP] * 2)]


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = [("%s_%s_%d" % (n, f, p), w, f == "B", p) for n, w in WORDS for f in "AB" for p in (0, 1)]
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, w, b, p) in enumerate(rows, 1):
            K.write(out, name, mk463.kit(w, b, p))
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out537"))
