"""Five-hundred-and-thirty-eighth round: AAC 0x1380, 0x1382 and 0x13CC.

mk108: on the route silicon's e4 is 0 at 0x1385 (x17 0x3FD) and e1 is 1 after 0x13CC (x17 0).
0x1382 (06e00016 00040002 8c000105) has 0x136C's shape (s5 <-> e8), with s7 and maybe e4; x17
leaves it without effect.  Kit 463's frames (A / B, p 0 / 1) and dump:
  1380, 1382: the word between frame and dump.
  13cc: the word at its own q, because its jump is relative (0x13CC -> 0x1AD): q 0 jmp to the
  frame, which ends at 0x13CC; two nops in the slots, halts, and the dump at 0x1AD.
Each _<f>_<p>.  Read 292 bytes.  Wipe first.

    python3 -I mk538.py [OUTDIR]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)
import kitlib as K  # noqa: E402
import mk463  # noqa: E402

W1380 = [0xDC333031, 0x20240305]
W1382 = [0x06E00016, 0x00040002, 0x8C000105]
W13CC = [0x000001C0, 0xB7840008, 0x0000001F, 0x00000001, 0x0010C020, 0x14000030, 0x00000000]
HALT = K.asm("x17.halt")
LAND = 0x1AD
WORD = 0x13CC
MARK = 0xDEADBEE1


def pad(w, to):
    n = to - len(w)
    assert n >= 0
    return w + [K.NOP] * (n % len(HALT)) + HALT * (n // len(HALT))


def placed(word, shift, p):
    """The word at WORD behind kit 463's frame, its dump at LAND."""
    w = mk463.kit([MARK], shift, p)
    i = w.index(MARK)
    frame, dump = w[:i], w[i + 1:-0x200 * len(HALT)] + HALT * 4
    start = WORD - len(frame)
    out = K.asm("jmp #0x1, #0x0, #%#x" % start) + [K.NOP] * 2
    out = pad(pad(out, LAND) + dump, start) + frame
    assert len(out) == WORD
    return out + word + [K.NOP] * 2 + HALT * 0x40


def main(out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for f in "AB":
        for p in (0, 1):
            rows += [("%s_%s_%d" % (n, f, p), mk463.kit(w, f == "B", p)) for n, w in (("1380", W1380), ("1382", W1382))]
            rows.append(("13cc_%s_%d" % (f, p), placed(W13CC, f == "B", p)))
    with open(os.path.join(out, "INDEX"), "w") as f:
        for i, (name, words) in enumerate(rows, 1):
            K.write(out, name, words)
            f.write("%d %s one 292\n" % (i, name))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "out538"))
